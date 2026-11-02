#ifndef KEYFLOW_MULTITOUCH_BRIDGE_H
#define KEYFLOW_MULTITOUCH_BRIDGE_H

#include <stdbool.h>
#include <stdint.h>

typedef struct {
    int32_t identifier;
    int32_t state;
    float x;
    float y;
    float size;
} KFMTouchPoint;

// The trackpad a forwarded frame came from.
typedef struct {
    // Position of the device among those opened by the current start.
    int32_t device_index;
    // Physical sensor surface size, or zero when the device does not report it.
    int32_t surface_width;
    int32_t surface_height;
} KFMTFrameSource;

typedef void (*KFMTFrameCallback)(
    const KFMTouchPoint *points,
    int32_t count,
    double timestamp,
    KFMTFrameSource source,
    void *context
);

typedef int32_t KFMTStatus;
enum {
    KFMTStatusAvailable = 0,
    KFMTStatusInvalidCallback = 1,
    KFMTStatusFrameworkUnavailable = 2,
    KFMTStatusRequiredSymbolsUnavailable = 3,
    KFMTStatusDefaultDeviceUnavailable = 4,
    KFMTStatusStartFailed = 5,
    KFMTStatusImplausibleFrames = 6,
    // One of several trackpads sent implausible frames and was disabled; the
    // others keep delivering. Informational, the provider keeps running.
    KFMTStatusDeviceDisabled = 7
};

// Invoked on the MultitouchSupport thread. With KFMTStatusImplausibleFrames it is
// invoked at most once per start, after every open device sent a run of frames
// that do not match the validated MTTouch layout; forwarding has stopped and the
// owner should call KFMTStop. KFMTStatusDeviceDisabled reports a device that
// failed while others still deliver.
typedef void (*KFMTFaultCallback)(KFMTStatus status, void *context);

KFMTStatus KFMTGetAvailabilityStatus(void);
KFMTStatus KFMTGetLastStartStatus(void);
bool KFMTIsAvailable(void);
// Bit N represents an active contact count of N. Bit zero is intentionally unused.
// Movement and stationary demand are separate so one Hold definition cannot make
// every other contact count cross the native boundary at display rate. Boundary
// demand forwards only a lifecycle's first frame, its contact-count changes and
// its release, for counts whose consumers need only the count (physical clicks).
void KFMTSetCapturePolicy(
    uint32_t movement_contact_mask,
    uint32_t stationary_contact_mask,
    uint32_t boundary_contact_mask
);
// Opens every multitouch trackpad, built-in and external (mice are skipped), and
// falls back to the system default device. Frames form one stream: the first
// device that reports captured contacts while no lifecycle is active owns the
// stream until its release frame. Other devices' frames are ignored meanwhile,
// and a device whose contacts were down during that lifecycle waits for its own
// release. Frames are delivered serially. Frame and fault callbacks receive
// `context`.
bool KFMTStart(KFMTFrameCallback callback, KFMTFaultCallback fault_callback, void *context);
// Stops only when `context` owns the running client. Returns after every frame or
// fault callback already in progress has returned, so the caller may then release
// `context`. Must not be called from a frame callback.
void KFMTStop(void *context);
// False when any open device reports it is no longer running. Unknown is reported
// as running.
bool KFMTIsDeviceRunning(void);
// Physical sensor surface size of the device that owns the stream, else of the last
// owner, else of the first device opened, when the framework reports it.
bool KFMTGetSurfaceDimensions(int32_t *width, int32_t *height);

// Test support: attaches a client without MultitouchSupport (fails while a device runs)
// and drives the native filter with synthetic frames in the public point layout from
// one device of unknown size.
bool KFMTTestAttachClient(KFMTFrameCallback callback, KFMTFaultCallback fault_callback, void *context);
void KFMTTestDeliverFrame(const KFMTouchPoint *points, int32_t count, double timestamp);

// Test support: synthetic devices run through the same enumeration, classification,
// start-status and registration path as KFMTStart. KFMTStop releases them.
typedef struct {
    int32_t family_id;
    int32_t surface_width;
    int32_t surface_height;
    // Zero starts; any other value is the device's start failure.
    int32_t start_status;
} KFMTTestDevice;

// `listed` false simulates a framework without a device list, so only the first
// device opens as the default. Fails while a device runs.
bool KFMTTestStartDevices(
    const KFMTTestDevice *devices,
    int32_t count,
    bool listed,
    KFMTFrameCallback callback,
    KFMTFaultCallback fault_callback,
    void *context
);
// Delivers a frame from synthetic device `index` when its callback is registered.
void KFMTTestDeliverDeviceFrame(int32_t index, const KFMTouchPoint *points, int32_t count, double timestamp);
void KFMTTestSetDeviceRunning(int32_t index, bool running);
// Whether synthetic device `index` is registered and started.
bool KFMTTestIsDeviceStarted(int32_t index);

#endif
