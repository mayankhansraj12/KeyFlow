#include "KeyFlowMultitouchBridgeInternal.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <pthread.h>
#include <stddef.h>
#include <string.h>

static const char *framework_path =
    "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport";

typedef struct {
    MTDeviceRef device;
    // Created with MTDeviceCreateDefault, so this bridge owns one reference.
    bool releases_device;
    bool registered;
    bool started;
} DeviceSlot;

// Guards the device lifecycle. Frame filtering and client calls use the filter's
// own locks, so a slow client never blocks start, stop or a health query.
static pthread_mutex_t device_lock = PTHREAD_MUTEX_INITIALIZER;
static bool devices_open = false;
static void *framework_handle = NULL;
static KFMTDriver driver;
static DeviceSlot slots[KFMT_MAXIMUM_DEVICES];
static KFMTFilterDevice descriptors[KFMT_MAXIMUM_DEVICES];
static int32_t slot_count = 0;
// The +1 device list that owns every listed device until the devices are released.
static CFArrayRef device_list = NULL;
static KFMTStatus last_start_status = KFMTStatusStartFailed;

static bool resolve_symbol(void *handle, const char *name, void **result) {
    *result = dlsym(handle, name);
    return *result != NULL;
}

static void set_last_start_status(KFMTStatus status) {
    pthread_mutex_lock(&device_lock);
    last_start_status = status;
    pthread_mutex_unlock(&device_lock);
}

static int contact_frame_callback(
    MTDeviceRef callback_device,
    MTTouch *touches,
    int32_t count,
    double timestamp,
    int32_t frame
) {
    (void)frame;
    KFMTFilterProcessFrame(callback_device, touches, count, timestamp);
    return 0;
}

KFMTStatus KFMTGetAvailabilityStatus(void) {
    void *handle = dlopen(framework_path, RTLD_LAZY | RTLD_LOCAL);
    if (handle == NULL) {
        return KFMTStatusFrameworkUnavailable;
    }
    bool available =
        dlsym(handle, "MTDeviceCreateDefault") != NULL &&
        dlsym(handle, "MTRegisterContactFrameCallback") != NULL &&
        dlsym(handle, "MTDeviceStart") != NULL &&
        dlsym(handle, "MTDeviceStop") != NULL;
    dlclose(handle);
    return available ? KFMTStatusAvailable : KFMTStatusRequiredSymbolsUnavailable;
}

KFMTStatus KFMTGetLastStartStatus(void) {
    pthread_mutex_lock(&device_lock);
    KFMTStatus status = last_start_status;
    pthread_mutex_unlock(&device_lock);
    return status;
}

bool KFMTIsAvailable(void) {
    return KFMTGetAvailabilityStatus() == KFMTStatusAvailable;
}

// Family identifiers below 98 belong to no supported trackpad; 112 and 113 are the
// Magic Mouse generations, whose surface also reports contacts.
static bool family_is_trackpad(int32_t family) {
    return family >= 98 && family != 112 && family != 113;
}

// Fills `found` with the devices to open and returns how many. The device list is
// used only when its devices can be classified; otherwise, or when it yields no
// trackpad, the system default device is opened as before.
static int32_t enumerate_devices(const KFMTDriver *source, DeviceSlot *found, CFArrayRef *list_out) {
    int32_t found_count = 0;
    *list_out = NULL;
    CFArrayRef list =
        source->create_list != NULL && source->get_family_id != NULL ? source->create_list() : NULL;
    if (list != NULL) {
        CFIndex count = CFArrayGetCount(list);
        for (CFIndex index = 0; index < count && found_count < KFMT_MAXIMUM_DEVICES; index++) {
            MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(list, index);
            int32_t family = 0;
            if (device == NULL) {
                continue;
            }
            source->get_family_id(device, &family);
            if (family_is_trackpad(family)) {
                found[found_count++] = (DeviceSlot){device, false, false, false};
            }
        }
        if (found_count > 0) {
            *list_out = list;
        } else {
            CFRelease(list);
        }
    }
    if (found_count == 0) {
        MTDeviceRef device = source->create_default();
        if (device != NULL) {
            found[found_count++] = (DeviceSlot){device, true, false, false};
        }
    }
    return found_count;
}

static void release_devices_for_client(void *context) {
    // Detaching first guarantees that no frame or fault callback is still using the
    // client's context once the devices are torn down and the caller releases it.
    if (!KFMTFilterDetachClient(context)) {
        return;
    }
    pthread_mutex_lock(&device_lock);
    DeviceSlot current_slots[KFMT_MAXIMUM_DEVICES];
    int32_t current_count = slot_count;
    KFMTDriver current_driver = driver;
    CFArrayRef current_list = device_list;
    void *current_handle = framework_handle;
    memcpy(current_slots, slots, sizeof(slots));
    memset(slots, 0, sizeof(slots));
    memset(descriptors, 0, sizeof(descriptors));
    memset(&driver, 0, sizeof(driver));
    slot_count = 0;
    device_list = NULL;
    framework_handle = NULL;
    devices_open = false;
    pthread_mutex_unlock(&device_lock);

    for (int32_t index = 0; index < current_count; index++) {
        DeviceSlot *slot = &current_slots[index];
        if (slot->registered && current_driver.unregister_callback != NULL) {
            current_driver.unregister_callback(slot->device, contact_frame_callback);
        }
        if (slot->started) {
            current_driver.stop(slot->device);
        }
        if (slot->releases_device && current_driver.release != NULL) {
            current_driver.release(slot->device);
        }
    }
    if (current_list != NULL) {
        CFRelease(current_list);
    }
    if (current_handle != NULL) {
        dlclose(current_handle);
    }
}

bool KFMTDeviceSetStart(
    const KFMTDriver *source,
    void *handle,
    KFMTFrameCallback callback,
    KFMTFaultCallback fault_callback,
    void *context
) {
    DeviceSlot found[KFMT_MAXIMUM_DEVICES];
    KFMTFilterDevice found_descriptors[KFMT_MAXIMUM_DEVICES];
    CFArrayRef list = NULL;
    int32_t found_count = enumerate_devices(source, found, &list);
    if (found_count == 0) {
        if (handle != NULL) {
            dlclose(handle);
        }
        set_last_start_status(KFMTStatusDefaultDeviceUnavailable);
        return false;
    }
    for (int32_t index = 0; index < found_count; index++) {
        int32_t width = 0;
        int32_t height = 0;
        if (source->get_surface_dimensions == NULL ||
            source->get_surface_dimensions(found[index].device, &width, &height) != 0) {
            width = 0;
            height = 0;
        }
        found_descriptors[index] = (KFMTFilterDevice){found[index].device, width, height};
    }

    pthread_mutex_lock(&device_lock);
    driver = *source;
    framework_handle = handle;
    device_list = list;
    slot_count = found_count;
    memcpy(slots, found, sizeof(DeviceSlot) * (size_t)found_count);
    memcpy(descriptors, found_descriptors, sizeof(KFMTFilterDevice) * (size_t)found_count);
    devices_open = true;
    last_start_status = KFMTStatusAvailable;
    pthread_mutex_unlock(&device_lock);

    KFMTFilterAttachClient(callback, fault_callback, context, found_descriptors, found_count);
    int32_t started_count = 0;
    for (int32_t index = 0; index < found_count; index++) {
        MTDeviceRef device = found[index].device;
        source->register_callback(device, contact_frame_callback);
        bool started = source->start(device, 0) == 0;
        if (!started) {
            // A device that cannot start must not take the others down.
            if (source->unregister_callback != NULL) {
                source->unregister_callback(device, contact_frame_callback);
            }
            KFMTFilterRemoveDevice(device);
        }
        started_count += started ? 1 : 0;
        pthread_mutex_lock(&device_lock);
        slots[index].registered = started;
        slots[index].started = started;
        pthread_mutex_unlock(&device_lock);
    }
    if (started_count == 0) {
        // Undo every registration before returning so no callback outlives the
        // caller's decision to release its context.
        release_devices_for_client(context);
        set_last_start_status(KFMTStatusStartFailed);
        return false;
    }
    return true;
}

static bool resolve_driver(void *handle, KFMTDriver *resolved) {
    memset(resolved, 0, sizeof(*resolved));
    bool required =
        resolve_symbol(handle, "MTDeviceCreateDefault", (void **)&resolved->create_default) &&
        resolve_symbol(handle, "MTRegisterContactFrameCallback", (void **)&resolved->register_callback) &&
        resolve_symbol(handle, "MTDeviceStart", (void **)&resolved->start) &&
        resolve_symbol(handle, "MTDeviceStop", (void **)&resolved->stop);
    resolve_symbol(handle, "MTDeviceCreateList", (void **)&resolved->create_list);
    resolve_symbol(handle, "MTDeviceGetFamilyID", (void **)&resolved->get_family_id);
    resolve_symbol(handle, "MTUnregisterContactFrameCallback", (void **)&resolved->unregister_callback);
    resolve_symbol(handle, "MTDeviceRelease", (void **)&resolved->release);
    resolve_symbol(handle, "MTDeviceIsRunning", (void **)&resolved->is_running);
    resolve_symbol(handle, "MTDeviceGetSensorSurfaceDimensions", (void **)&resolved->get_surface_dimensions);
    return required;
}

bool KFMTStart(KFMTFrameCallback callback, KFMTFaultCallback fault_callback, void *context) {
    if (callback == NULL) {
        set_last_start_status(KFMTStatusInvalidCallback);
        return false;
    }

    KFMTFilterDevice started_descriptors[KFMT_MAXIMUM_DEVICES];
    int32_t started_count = 0;
    pthread_mutex_lock(&device_lock);
    bool is_open = devices_open;
    for (int32_t index = 0; index < slot_count; index++) {
        if (slots[index].started) {
            started_descriptors[started_count++] = descriptors[index];
        }
    }
    pthread_mutex_unlock(&device_lock);
    if (is_open) {
        KFMTFilterAttachClient(callback, fault_callback, context, started_descriptors, started_count);
        set_last_start_status(KFMTStatusAvailable);
        return true;
    }

    void *handle = dlopen(framework_path, RTLD_LAZY | RTLD_LOCAL);
    if (handle == NULL) {
        set_last_start_status(KFMTStatusFrameworkUnavailable);
        return false;
    }
    KFMTDriver resolved;
    if (!resolve_driver(handle, &resolved)) {
        dlclose(handle);
        set_last_start_status(KFMTStatusRequiredSymbolsUnavailable);
        return false;
    }
    return KFMTDeviceSetStart(&resolved, handle, callback, fault_callback, context);
}

void KFMTStop(void *context) {
    release_devices_for_client(context);
}

bool KFMTDeviceSetIsOpen(void) {
    pthread_mutex_lock(&device_lock);
    bool is_open = devices_open;
    pthread_mutex_unlock(&device_lock);
    return is_open;
}

bool KFMTIsDeviceRunning(void) {
    pthread_mutex_lock(&device_lock);
    bool running = true;
    for (int32_t index = 0; driver.is_running != NULL && index < slot_count; index++) {
        if (slots[index].started && !driver.is_running(slots[index].device)) {
            running = false;
        }
    }
    pthread_mutex_unlock(&device_lock);
    return running;
}

bool KFMTGetSurfaceDimensions(int32_t *width, int32_t *height) {
    if (width == NULL || height == NULL) {
        return false;
    }
    return KFMTFilterGetSurfaceDimensions(width, height);
}
