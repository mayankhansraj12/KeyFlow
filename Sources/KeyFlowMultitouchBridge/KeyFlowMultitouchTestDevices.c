#include "KeyFlowMultitouchBridgeInternal.h"

#include <CoreFoundation/CoreFoundation.h>
#include <pthread.h>
#include <string.h>

// Test support only. Synthetic devices stand in for MultitouchSupport so the
// device lifecycle and frame filter can be exercised without hardware.

typedef struct {
    KFMTTestDevice specification;
    MTContactCallback callback;
    bool started;
    bool running;
} SyntheticDevice;

static pthread_mutex_t synthetic_lock = PTHREAD_MUTEX_INITIALIZER;
static SyntheticDevice synthetic_devices[KFMT_MAXIMUM_DEVICES];
static int32_t synthetic_count = 0;
static bool synthetic_listed = false;
// Identifies the single unsized device of KFMTTestAttachClient.
static const char unsized_device_key = 0;

static SyntheticDevice *synthetic_device(MTDeviceRef device) {
    return (SyntheticDevice *)device;
}

static const void *synthetic_create_list(void) {
    const void *values[KFMT_MAXIMUM_DEVICES];
    pthread_mutex_lock(&synthetic_lock);
    int32_t count = synthetic_listed ? synthetic_count : 0;
    for (int32_t index = 0; index < count; index++) {
        values[index] = &synthetic_devices[index];
    }
    pthread_mutex_unlock(&synthetic_lock);
    // No value callbacks: the array borrows the static synthetic devices.
    return count > 0 ? CFArrayCreate(kCFAllocatorDefault, values, count, NULL) : NULL;
}

static MTDeviceRef synthetic_create_default(void) {
    pthread_mutex_lock(&synthetic_lock);
    MTDeviceRef device = synthetic_count > 0 ? &synthetic_devices[0] : NULL;
    pthread_mutex_unlock(&synthetic_lock);
    return device;
}

static void synthetic_register(MTDeviceRef device, MTContactCallback callback) {
    pthread_mutex_lock(&synthetic_lock);
    synthetic_device(device)->callback = callback;
    pthread_mutex_unlock(&synthetic_lock);
}

static void synthetic_unregister(MTDeviceRef device, MTContactCallback callback) {
    (void)callback;
    pthread_mutex_lock(&synthetic_lock);
    synthetic_device(device)->callback = NULL;
    pthread_mutex_unlock(&synthetic_lock);
}

static int32_t synthetic_start(MTDeviceRef device, int32_t mode) {
    (void)mode;
    pthread_mutex_lock(&synthetic_lock);
    int32_t status = synthetic_device(device)->specification.start_status;
    synthetic_device(device)->started = status == 0;
    pthread_mutex_unlock(&synthetic_lock);
    return status;
}

static void synthetic_stop(MTDeviceRef device) {
    pthread_mutex_lock(&synthetic_lock);
    synthetic_device(device)->started = false;
    pthread_mutex_unlock(&synthetic_lock);
}

static void synthetic_release(MTDeviceRef device) {
    (void)device;
}

static bool synthetic_is_running(MTDeviceRef device) {
    pthread_mutex_lock(&synthetic_lock);
    bool running = synthetic_device(device)->running;
    pthread_mutex_unlock(&synthetic_lock);
    return running;
}

static int32_t synthetic_surface_dimensions(MTDeviceRef device, int32_t *width, int32_t *height) {
    pthread_mutex_lock(&synthetic_lock);
    *width = synthetic_device(device)->specification.surface_width;
    *height = synthetic_device(device)->specification.surface_height;
    pthread_mutex_unlock(&synthetic_lock);
    return *width > 0 && *height > 0 ? 0 : 1;
}

static int32_t synthetic_family_id(MTDeviceRef device, int32_t *family) {
    pthread_mutex_lock(&synthetic_lock);
    *family = synthetic_device(device)->specification.family_id;
    pthread_mutex_unlock(&synthetic_lock);
    return 0;
}

static int32_t synthetic_touches(const KFMTouchPoint *points, int32_t count, MTTouch *touches) {
    memset(touches, 0, sizeof(MTTouch) * 64);
    int32_t populated = count < 0 ? 0 : (count > 64 ? 64 : count);
    for (int32_t index = 0; points != NULL && index < populated; index++) {
        touches[index].identifier = points[index].identifier;
        touches[index].state = points[index].state;
        touches[index].normalized.position.x = points[index].x;
        touches[index].normalized.position.y = points[index].y;
        touches[index].size = points[index].size;
    }
    return populated;
}

bool KFMTTestAttachClient(
    KFMTFrameCallback callback,
    KFMTFaultCallback fault_callback,
    void *context
) {
    if (callback == NULL || KFMTDeviceSetIsOpen()) {
        return false;
    }
    KFMTFilterDevice device = {&unsized_device_key, 0, 0};
    KFMTFilterAttachClient(callback, fault_callback, context, &device, 1);
    return true;
}

void KFMTTestDeliverFrame(const KFMTouchPoint *points, int32_t count, double timestamp) {
    MTTouch touches[64];
    synthetic_touches(points, count, touches);
    KFMTFilterProcessFrame(&unsized_device_key, points == NULL ? NULL : touches, count, timestamp);
}

bool KFMTTestStartDevices(
    const KFMTTestDevice *devices,
    int32_t count,
    bool listed,
    KFMTFrameCallback callback,
    KFMTFaultCallback fault_callback,
    void *context
) {
    if (callback == NULL || devices == NULL || count < 1 || count > KFMT_MAXIMUM_DEVICES ||
        KFMTDeviceSetIsOpen()) {
        return false;
    }
    pthread_mutex_lock(&synthetic_lock);
    memset(synthetic_devices, 0, sizeof(synthetic_devices));
    for (int32_t index = 0; index < count; index++) {
        synthetic_devices[index].specification = devices[index];
        synthetic_devices[index].running = true;
    }
    synthetic_count = count;
    synthetic_listed = listed;
    pthread_mutex_unlock(&synthetic_lock);

    static const KFMTDriver synthetic_driver = {
        .create_list = synthetic_create_list,
        .create_default = synthetic_create_default,
        .register_callback = synthetic_register,
        .unregister_callback = synthetic_unregister,
        .start = synthetic_start,
        .stop = synthetic_stop,
        .release = synthetic_release,
        .is_running = synthetic_is_running,
        .get_surface_dimensions = synthetic_surface_dimensions,
        .get_family_id = synthetic_family_id,
    };
    return KFMTDeviceSetStart(&synthetic_driver, NULL, callback, fault_callback, context);
}

void KFMTTestDeliverDeviceFrame(int32_t index, const KFMTouchPoint *points, int32_t count, double timestamp) {
    if (index < 0 || index >= KFMT_MAXIMUM_DEVICES) {
        return;
    }
    pthread_mutex_lock(&synthetic_lock);
    MTContactCallback callback =
        synthetic_devices[index].started ? synthetic_devices[index].callback : NULL;
    pthread_mutex_unlock(&synthetic_lock);
    if (callback == NULL) {
        return;
    }
    MTTouch touches[64];
    synthetic_touches(points, count, touches);
    callback(&synthetic_devices[index], points == NULL ? NULL : touches, count, timestamp, 0);
}

void KFMTTestSetDeviceRunning(int32_t index, bool running) {
    if (index < 0 || index >= KFMT_MAXIMUM_DEVICES) {
        return;
    }
    pthread_mutex_lock(&synthetic_lock);
    synthetic_devices[index].running = running;
    pthread_mutex_unlock(&synthetic_lock);
}

bool KFMTTestIsDeviceStarted(int32_t index) {
    if (index < 0 || index >= KFMT_MAXIMUM_DEVICES) {
        return false;
    }
    pthread_mutex_lock(&synthetic_lock);
    bool started = synthetic_devices[index].started && synthetic_devices[index].callback != NULL;
    pthread_mutex_unlock(&synthetic_lock);
    return started;
}
