#include "KeyFlowWindowServerBridge.h"

#include <CoreGraphics/CoreGraphics.h>
#include <dlfcn.h>
#include <pthread.h>
#include <string.h>

typedef struct {
    uint32_t high;
    uint32_t low;
} KFWProcessSerialNumber;

typedef int32_t (*KFWGetProcessForPID)(pid_t, KFWProcessSerialNumber *);
typedef CGError (*KFWSetFrontProcess)(KFWProcessSerialNumber *, uint32_t, uint32_t);
typedef CGError (*KFWPostEventRecord)(KFWProcessSerialNumber *, uint8_t *);
// AXError is a 32-bit enum; zero is kAXErrorSuccess.
typedef int32_t (*KFWCopyAccessibilityWindowID)(CFTypeRef, uint32_t *);

static const char *skylight_path =
    "/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight";

static pthread_once_t symbols_once = PTHREAD_ONCE_INIT;
static KFWStatus focus_status = KFWStatusFrameworkUnavailable;
static KFWGetProcessForPID get_process_for_pid = NULL;
static KFWSetFrontProcess set_front_process = NULL;
static KFWPostEventRecord post_event_record = NULL;
static KFWCopyAccessibilityWindowID copy_accessibility_window_id = NULL;

static void resolve_symbols(void) {
    // HIServices is loaded by every AppKit process; a missing symbol only disables exact mapping.
    copy_accessibility_window_id =
        (KFWCopyAccessibilityWindowID)dlsym(RTLD_DEFAULT, "_AXUIElementGetWindow");

    // SkyLight backs AppKit and is never unloaded, so the handle intentionally stays open.
    void *handle = dlopen(skylight_path, RTLD_LAZY | RTLD_LOCAL);
    if (handle == NULL) {
        focus_status = KFWStatusFrameworkUnavailable;
        return;
    }
    get_process_for_pid = (KFWGetProcessForPID)dlsym(RTLD_DEFAULT, "GetProcessForPID");
    set_front_process = (KFWSetFrontProcess)dlsym(handle, "_SLPSSetFrontProcessWithOptions");
    post_event_record = (KFWPostEventRecord)dlsym(handle, "SLPSPostEventRecordTo");
    bool resolved = get_process_for_pid != NULL && set_front_process != NULL && post_event_record != NULL;
    focus_status = resolved ? KFWStatusAvailable : KFWStatusRequiredSymbolsUnavailable;
}

static void reset_report(KFWFocusReport *report) {
    report->process_lookup = INT32_MIN;
    report->set_front_process = INT32_MIN;
    report->key_window_down = INT32_MIN;
    report->key_window_up = INT32_MIN;
}

static bool post_key_window_event(
    KFWProcessSerialNumber *process,
    uint32_t window_id,
    KFWFocusReport *report
) {
    // Event-record layout adapted from yabai's MIT-licensed window focus implementation
    // (window_manager_make_key_window). See the bundled ThirdPartyNotices.txt. Delivery is by
    // window id at an off-content point.
    //
    // Deliberate divergence: yabai fills the 16 location bytes at 0x20 with 0xFF and posts a
    // 0xF8-byte record. KeyFlow stores the CGPoint {-1, -1} there and zero-fills a 0x100-byte
    // record. This exact payload shipped in KeyFlow 0.1.7 and is kept unchanged because a
    // different layout cannot be validated here without hardware. SkyLight only reports
    // delivery, not how the record was interpreted, so each step is reported separately.
    uint8_t bytes[0x100] = {0};
    const CGPoint off_content = {.x = -1, .y = -1};
    bytes[0x04] = 0xf8;
    bytes[0x3a] = 0x10;
    memcpy(bytes + 0x20, &off_content, sizeof(off_content));
    memcpy(bytes + 0x3c, &window_id, sizeof(window_id));

    bytes[0x08] = (uint8_t)kCGEventLeftMouseDown;
    CGError down = post_event_record(process, bytes);
    report->key_window_down = (int32_t)down;
    bytes[0x08] = (uint8_t)kCGEventLeftMouseUp;
    CGError up = post_event_record(process, bytes);
    report->key_window_up = (int32_t)up;
    return down == kCGErrorSuccess && up == kCGErrorSuccess;
}

KFWStatus KFWGetFocusAvailability(void) {
    pthread_once(&symbols_once, resolve_symbols);
    return focus_status;
}

bool KFWFocusWindow(pid_t process_id, uint32_t window_id, KFWFocusReport *report) {
    KFWFocusReport local_report;
    KFWFocusReport *steps = report != NULL ? report : &local_report;
    reset_report(steps);
    if (process_id <= 0 || window_id == 0 || KFWGetFocusAvailability() != KFWStatusAvailable) {
        return false;
    }

    KFWProcessSerialNumber process = {0};
    steps->process_lookup = get_process_for_pid(process_id, &process);
    if (steps->process_lookup != 0) {
        return false;
    }

    // 0x200 marks the request as user-generated and, unlike 0x100, does not raise all windows.
    CGError front = set_front_process(&process, window_id, 0x200);
    steps->set_front_process = (int32_t)front;
    return front == kCGErrorSuccess && post_key_window_event(&process, window_id, steps);
}

bool KFWAccessibilityWindowIDAvailable(void) {
    pthread_once(&symbols_once, resolve_symbols);
    return copy_accessibility_window_id != NULL;
}

bool KFWGetAccessibilityWindowID(CFTypeRef element, uint32_t *window_id) {
    if (element == NULL || window_id == NULL || !KFWAccessibilityWindowIDAvailable()) {
        return false;
    }
    uint32_t resolved = 0;
    if (copy_accessibility_window_id(element, &resolved) != 0 || resolved == 0) {
        return false;
    }
    *window_id = resolved;
    return true;
}
