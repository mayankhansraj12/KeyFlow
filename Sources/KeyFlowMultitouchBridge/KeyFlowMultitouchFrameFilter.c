#include "KeyFlowMultitouchBridgeInternal.h"

#include <math.h>
#include <pthread.h>
#include <stddef.h>
#include <string.h>

// Device threads may call in concurrently. This lock serializes deciding and
// delivering each frame, so the client receives frames in the order stream
// ownership was decided (one device's release always precedes the next device's
// first frame). It is always acquired before `filter_lock`.
static pthread_mutex_t delivery_lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_mutex_t filter_lock = PTHREAD_MUTEX_INITIALIZER;
// Client callbacks run outside `filter_lock`. Detaching or replacing a client waits
// on this condition until every call already in progress has returned, so the
// owner may release its context afterwards.
static pthread_cond_t client_calls_drained = PTHREAD_COND_INITIALIZER;
static int32_t client_calls_in_flight = 0;
static int32_t drain_waiters = 0;
// Calls made by the current thread; a stop issued from inside a callback waits only
// for other threads instead of deadlocking on itself.
static _Thread_local int32_t client_calls_on_this_thread = 0;
static KFMTFrameCallback client_callback = NULL;
static KFMTFaultCallback client_fault_callback = NULL;
static void *client_context = NULL;

typedef struct {
    KFMTFilterDevice descriptor;
    int32_t consecutive_implausible_frames;
    bool disabled;
    // Its contacts were down while another device owned the stream; its frames are
    // ignored until they lift, so a gesture is never joined halfway through.
    bool waits_for_release;
} DeviceState;

static DeviceState devices[KFMT_MAXIMUM_DEVICES];
static int32_t device_count = 0;
// The device whose lifecycle is being forwarded, or -1 when none is active.
static int32_t owner_device = -1;
// The device whose surface describes the stream: the owner, else the last owner.
static int32_t surface_device = 0;
static bool forwarding_disabled = false;
static double last_forwarded_timestamp = 0;
static int32_t last_forwarded_active_count = 0;
static int32_t last_forwarded_identifiers[32];
static float last_forwarded_x[32];
static float last_forwarded_y[32];
static uint32_t movement_contact_mask = (1u << 3) | (1u << 4) | (1u << 5);
static uint32_t stationary_contact_mask = 0;
static uint32_t boundary_contact_mask = 0;

// MultitouchSupport can deliver substantially faster than the app can display or act on.
// A 60 Hz ceiling preserves one update per display frame and prevents raw input from
// flooding Swift's main actor. Contact-count changes and the final release always pass.
static const double minimum_frame_interval = 1.0 / 60.0;
// Stationary contacts fluctuate slightly even when the fingers are resting. Compare
// against the last delivered positions so genuine slow movement still accumulates.
static const float minimum_position_delta = 0.0015f;
// A changed private MTTouch layout shows up as impossible states, counts or
// coordinates. Touching contacts may sit marginally outside the unit square.
static const float plausible_position_margin = 0.05f;
// Roughly a quarter second of device frames. Isolated glitches are only dropped.
static const int32_t implausible_frame_limit = 16;

// What one call hands to the client once `filter_lock` is released.
typedef struct {
    bool calls_client;
    bool forwards_release;
    bool forwards_frame;
    KFMTStatus fault_status;
    KFMTFrameCallback frame_callback;
    KFMTFaultCallback fault_callback;
    void *context;
    KFMTFrameSource release_source;
    KFMTFrameSource source;
    double release_timestamp;
} Delivery;

static bool mask_contains_contact_count(uint32_t mask, int32_t contact_count) {
    return contact_count >= 1 && contact_count <= 5 && (mask & (1u << contact_count)) != 0;
}

static bool touch_is_plausible(const MTTouch *touch) {
    if (touch->state < 0 || touch->state > 7) {
        return false;
    }
    if (touch->state != 3 && touch->state != 4) {
        return true;
    }
    float x = touch->normalized.position.x;
    float y = touch->normalized.position.y;
    return isfinite(x) && isfinite(y) && isfinite(touch->size) && touch->size >= 0 &&
        x >= -plausible_position_margin && x <= 1 + plausible_position_margin &&
        y >= -plausible_position_margin && y <= 1 + plausible_position_margin;
}

static bool frame_is_plausible(const MTTouch *touches, int32_t count) {
    if (count < 0 || count > 32 || (count > 0 && touches == NULL)) {
        return false;
    }
    for (int32_t index = 0; index < count; index++) {
        if (!touch_is_plausible(&touches[index])) {
            return false;
        }
    }
    return true;
}

static int32_t copy_active_points(const MTTouch *touches, int32_t count, KFMTouchPoint *points) {
    int32_t active_count = 0;
    for (int32_t index = 0; index < count; index++) {
        if (touches[index].state != 3 && touches[index].state != 4) {
            continue;
        }
        points[active_count].identifier = touches[index].identifier;
        points[active_count].state = touches[index].state;
        points[active_count].x = touches[index].normalized.position.x;
        points[active_count].y = touches[index].normalized.position.y;
        points[active_count].size = touches[index].size;
        active_count++;
    }
    return active_count;
}

static bool contacts_moved_meaningfully(const KFMTouchPoint *points, int32_t active_count) {
    if (active_count != last_forwarded_active_count) {
        return true;
    }
    for (int32_t current_index = 0; current_index < active_count; current_index++) {
        int32_t previous_index = -1;
        for (int32_t candidate = 0; candidate < last_forwarded_active_count; candidate++) {
            if (last_forwarded_identifiers[candidate] == points[current_index].identifier) {
                previous_index = candidate;
                break;
            }
        }
        if (previous_index < 0 ||
            fabsf(points[current_index].x - last_forwarded_x[previous_index]) >= minimum_position_delta ||
            fabsf(points[current_index].y - last_forwarded_y[previous_index]) >= minimum_position_delta) {
            return true;
        }
    }
    return false;
}

static void remember_forwarded_contacts(const KFMTouchPoint *points, int32_t active_count) {
    last_forwarded_active_count = active_count;
    for (int32_t index = 0; index < active_count; index++) {
        last_forwarded_identifiers[index] = points[index].identifier;
        last_forwarded_x[index] = points[index].x;
        last_forwarded_y[index] = points[index].y;
    }
}

static void reset_sampling_locked(void) {
    owner_device = -1;
    last_forwarded_timestamp = 0;
    last_forwarded_active_count = 0;
}

static KFMTFrameSource source_locked(int32_t device) {
    KFMTFrameSource source = {device, 0, 0};
    if (device >= 0 && device < device_count) {
        source.surface_width = devices[device].descriptor.surface_width;
        source.surface_height = devices[device].descriptor.surface_height;
    }
    return source;
}

static int32_t device_index_locked(const void *key) {
    for (int32_t index = 0; index < device_count; index++) {
        if (devices[index].descriptor.key == key) {
            return index;
        }
    }
    return -1;
}

static void wait_for_client_calls_locked(void) {
    while (client_calls_in_flight > client_calls_on_this_thread) {
        drain_waiters++;
        pthread_cond_wait(&client_calls_drained, &filter_lock);
        drain_waiters--;
    }
}

static void finish_client_call(void) {
    client_calls_on_this_thread--;
    pthread_mutex_lock(&filter_lock);
    client_calls_in_flight--;
    if (drain_waiters > 0) {
        pthread_cond_broadcast(&client_calls_drained);
    }
    pthread_mutex_unlock(&filter_lock);
}

static void replace_client_locked(
    KFMTFrameCallback callback,
    KFMTFaultCallback fault_callback,
    void *context,
    const KFMTFilterDevice *descriptors,
    int32_t count
) {
    client_callback = callback;
    client_fault_callback = fault_callback;
    client_context = context;
    forwarding_disabled = false;
    memset(devices, 0, sizeof(devices));
    device_count = 0;
    for (int32_t index = 0; descriptors != NULL && index < count && index < KFMT_MAXIMUM_DEVICES; index++) {
        devices[index].descriptor = descriptors[index];
        device_count++;
    }
    surface_device = 0;
    reset_sampling_locked();
    wait_for_client_calls_locked();
}

void KFMTFilterAttachClient(
    KFMTFrameCallback callback,
    KFMTFaultCallback fault_callback,
    void *context,
    const KFMTFilterDevice *descriptors,
    int32_t count
) {
    pthread_mutex_lock(&filter_lock);
    replace_client_locked(callback, fault_callback, context, descriptors, count);
    pthread_mutex_unlock(&filter_lock);
}

bool KFMTFilterDetachClient(void *context) {
    pthread_mutex_lock(&filter_lock);
    bool owns_client = context == client_context;
    if (owns_client) {
        replace_client_locked(NULL, NULL, NULL, NULL, 0);
    }
    pthread_mutex_unlock(&filter_lock);
    return owns_client;
}

// Stops forwarding from `device`. A lifecycle it owned ends with a synthesized
// release so the client never waits for a release that will not come.
static void disable_device_locked(int32_t device, Delivery *delivery) {
    devices[device].disabled = true;
    devices[device].waits_for_release = false;
    if (owner_device == device) {
        delivery->forwards_release = true;
        delivery->release_source = source_locked(device);
        delivery->release_timestamp = last_forwarded_timestamp;
        reset_sampling_locked();
    }
}

static bool has_enabled_device_locked(void) {
    for (int32_t index = 0; index < device_count; index++) {
        if (!devices[index].disabled) {
            return true;
        }
    }
    return false;
}

// Counts an implausible frame from `device`. Once its run is long enough that device
// is disabled; the provider faults only when no device is left.
static void record_implausible_frame_locked(int32_t device, Delivery *delivery) {
    devices[device].consecutive_implausible_frames++;
    if (devices[device].consecutive_implausible_frames < implausible_frame_limit) {
        return;
    }
    disable_device_locked(device, delivery);
    if (has_enabled_device_locked()) {
        delivery->fault_status = KFMTStatusDeviceDisabled;
    } else {
        forwarding_disabled = true;
        delivery->fault_status = KFMTStatusImplausibleFrames;
    }
}

static bool should_forward_locked(int32_t device, const KFMTouchPoint *points, int32_t active_count, double timestamp) {
    DeviceState *state = &devices[device];
    if (owner_device >= 0 && owner_device != device) {
        // Another trackpad owns the stream; contacts are never merged across devices.
        state->waits_for_release = active_count > 0;
        return false;
    }
    if (owner_device < 0 && state->waits_for_release) {
        state->waits_for_release = active_count > 0;
        return false;
    }
    bool owns_lifecycle = owner_device == device;
    bool movement_is_demanded = mask_contains_contact_count(movement_contact_mask, active_count);
    bool stationary_is_demanded = mask_contains_contact_count(stationary_contact_mask, active_count);
    bool can_start =
        movement_is_demanded || mask_contains_contact_count(boundary_contact_mask, active_count);
    if (can_start || (owns_lifecycle && active_count > 0)) {
        bool started = !owns_lifecycle;
        bool contact_count_changed = active_count != last_forwarded_active_count;
        bool interval_elapsed =
            timestamp <= last_forwarded_timestamp ||
            timestamp - last_forwarded_timestamp >= minimum_frame_interval;
        bool moved = contacts_moved_meaningfully(points, active_count);
        owner_device = device;
        surface_device = device;
        bool forwards =
            started || contact_count_changed ||
            (movement_is_demanded && interval_elapsed && (stationary_is_demanded || moved));
        if (forwards) {
            last_forwarded_timestamp = timestamp;
            remember_forwarded_contacts(points, active_count);
        }
        return forwards;
    }
    if (active_count == 0 && owns_lifecycle) {
        reset_sampling_locked();
        return true;
    }
    return false;
}

static void prepare_delivery_locked(Delivery *delivery) {
    bool reports_fault =
        delivery->fault_status != KFMTStatusAvailable && client_fault_callback != NULL;
    delivery->calls_client =
        client_callback != NULL &&
        (delivery->forwards_frame || delivery->forwards_release || reports_fault);
    if (!delivery->calls_client) {
        return;
    }
    delivery->frame_callback = client_callback;
    delivery->fault_callback = reports_fault ? client_fault_callback : NULL;
    delivery->context = client_context;
    client_calls_in_flight++;
}

static void deliver(const Delivery *delivery, const KFMTouchPoint *points, int32_t count, double timestamp) {
    if (!delivery->calls_client) {
        return;
    }
    client_calls_on_this_thread++;
    if (delivery->forwards_release) {
        delivery->frame_callback(
            NULL, 0, delivery->release_timestamp, delivery->release_source, delivery->context
        );
    }
    if (delivery->forwards_frame) {
        delivery->frame_callback(points, count, timestamp, delivery->source, delivery->context);
    }
    if (delivery->fault_callback != NULL) {
        delivery->fault_callback(delivery->fault_status, delivery->context);
    }
    finish_client_call();
}

void KFMTFilterRemoveDevice(const void *key) {
    Delivery delivery = {0};
    pthread_mutex_lock(&delivery_lock);
    pthread_mutex_lock(&filter_lock);
    int32_t device = device_index_locked(key);
    if (device >= 0 && !devices[device].disabled) {
        disable_device_locked(device, &delivery);
    }
    prepare_delivery_locked(&delivery);
    pthread_mutex_unlock(&filter_lock);
    deliver(&delivery, NULL, 0, 0);
    pthread_mutex_unlock(&delivery_lock);
}

void KFMTFilterProcessFrame(const void *device_key, const MTTouch *touches, int32_t count, double timestamp) {
    bool plausible = frame_is_plausible(touches, count);
    KFMTouchPoint points[32];
    int32_t active_count = plausible ? copy_active_points(touches, count, points) : 0;
    Delivery delivery = {0};

    pthread_mutex_lock(&delivery_lock);
    pthread_mutex_lock(&filter_lock);
    int32_t device = device_index_locked(device_key);
    if (client_callback != NULL && !forwarding_disabled && device >= 0 && !devices[device].disabled) {
        if (plausible) {
            devices[device].consecutive_implausible_frames = 0;
            delivery.forwards_frame = should_forward_locked(device, points, active_count, timestamp);
            delivery.source = source_locked(device);
        } else {
            record_implausible_frame_locked(device, &delivery);
        }
    }
    prepare_delivery_locked(&delivery);
    pthread_mutex_unlock(&filter_lock);
    deliver(&delivery, points, active_count, timestamp);
    pthread_mutex_unlock(&delivery_lock);
}

bool KFMTFilterGetSurfaceDimensions(int32_t *width, int32_t *height) {
    pthread_mutex_lock(&filter_lock);
    KFMTFrameSource source = source_locked(device_count > 0 ? surface_device : -1);
    pthread_mutex_unlock(&filter_lock);
    *width = source.surface_width;
    *height = source.surface_height;
    return *width > 0 && *height > 0;
}

void KFMTSetCapturePolicy(
    uint32_t requested_movement_contact_mask,
    uint32_t requested_stationary_contact_mask,
    uint32_t requested_boundary_contact_mask
) {
    const uint32_t supported_contact_mask =
        (1u << 1) | (1u << 2) | (1u << 3) | (1u << 4) | (1u << 5);
    uint32_t bounded_movement_mask =
        requested_movement_contact_mask & supported_contact_mask;
    uint32_t bounded_stationary_mask =
        requested_stationary_contact_mask & bounded_movement_mask;
    uint32_t bounded_boundary_mask =
        requested_boundary_contact_mask & supported_contact_mask & ~bounded_movement_mask;
    pthread_mutex_lock(&filter_lock);
    movement_contact_mask = bounded_movement_mask;
    stationary_contact_mask = bounded_stationary_mask;
    boundary_contact_mask = bounded_boundary_mask;
    // A policy replacement may happen while contacts are still down. Keep the
    // current lifecycle alive so its count transitions and final release reach
    // Swift; movement that is no longer demanded stops immediately. Reset
    // sampling state only when there is no lifecycle to terminate.
    if (owner_device < 0) {
        last_forwarded_timestamp = 0;
        last_forwarded_active_count = 0;
    }
    pthread_mutex_unlock(&filter_lock);
}
