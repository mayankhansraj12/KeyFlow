#ifndef KEYFLOW_MULTITOUCH_BRIDGE_INTERNAL_H
#define KEYFLOW_MULTITOUCH_BRIDGE_INTERNAL_H

#include "KeyFlowMultitouchBridge.h"

typedef struct {
    float x;
    float y;
} MTPoint;

typedef struct {
    MTPoint position;
    MTPoint velocity;
} MTVector;

// This compatibility layout is deliberately contained in this bridge. The
// Swift runtime sees only KFMTouchPoint and can disable this provider if the
// framework or ABI is unavailable on a future macOS release.
typedef struct {
    int32_t frame;
    int32_t padding;
    double timestamp;
    int32_t identifier;
    int32_t state;
    int32_t finger_id;
    int32_t hand_id;
    MTVector normalized;
    float size;
    int32_t zero1;
    float angle;
    float major_axis;
    float minor_axis;
    MTVector millimeters;
    int32_t zero2[2];
    float unknown;
} MTTouch;

typedef void *MTDeviceRef;
typedef int (*MTContactCallback)(MTDeviceRef, MTTouch *, int32_t, double, int32_t);

// The MultitouchSupport entry points the device lifecycle uses. Production
// resolves them with dlsym; the test devices supply synthetic ones so the same
// enumeration, start-status and registration path runs without hardware.
// Optional entries may be NULL.
typedef struct {
    // Optional. Returns a +1 CFArray of devices, or NULL.
    const void *(*create_list)(void);
    MTDeviceRef (*create_default)(void);
    void (*register_callback)(MTDeviceRef, MTContactCallback);
    void (*unregister_callback)(MTDeviceRef, MTContactCallback);
    // Returns an IOReturn-style status that is zero once the device runs.
    int32_t (*start)(MTDeviceRef, int32_t);
    void (*stop)(MTDeviceRef);
    void (*release)(MTDeviceRef);
    bool (*is_running)(MTDeviceRef);
    int32_t (*get_surface_dimensions)(MTDeviceRef, int32_t *, int32_t *);
    // Optional. Classifies list devices; without it only the default device opens.
    int32_t (*get_family_id)(MTDeviceRef, int32_t *);
} KFMTDriver;

// Opens the devices `driver` enumerates and attaches the client. `framework_handle`
// (may be NULL) is closed when the devices are released.
bool KFMTDeviceSetStart(
    const KFMTDriver *driver,
    void *framework_handle,
    KFMTFrameCallback callback,
    KFMTFaultCallback fault_callback,
    void *context
);
bool KFMTDeviceSetIsOpen(void);

// One device the frame filter accepts frames from. `key` identifies the device in
// frame callbacks.
typedef struct {
    const void *key;
    int32_t surface_width;
    int32_t surface_height;
} KFMTFilterDevice;

#define KFMT_MAXIMUM_DEVICES 8

// Frame filter shared by the device lifecycle and the test hooks. Attaching or
// detaching waits until every client call already in progress has returned.
void KFMTFilterAttachClient(
    KFMTFrameCallback callback,
    KFMTFaultCallback fault_callback,
    void *context,
    const KFMTFilterDevice *devices,
    int32_t device_count
);
bool KFMTFilterDetachClient(void *context);
// Stops accepting frames from one device (for example after its start failed). A
// lifecycle it owned ends with a synthesized release frame.
void KFMTFilterRemoveDevice(const void *key);
void KFMTFilterProcessFrame(const void *device_key, const MTTouch *touches, int32_t count, double timestamp);
bool KFMTFilterGetSurfaceDimensions(int32_t *width, int32_t *height);

#endif
