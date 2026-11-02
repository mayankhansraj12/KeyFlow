#ifndef KEYFLOW_WINDOW_SERVER_BRIDGE_H
#define KEYFLOW_WINDOW_SERVER_BRIDGE_H

#include <CoreFoundation/CoreFoundation.h>
#include <stdbool.h>
#include <stdint.h>
#include <sys/types.h>

typedef int32_t KFWStatus;
enum {
    KFWStatusAvailable = 0,
    KFWStatusFrameworkUnavailable = 1,
    KFWStatusRequiredSymbolsUnavailable = 2
};

// Raw result of every private step of one focus request. A step that did not run keeps
// INT32_MIN, so callers can log exactly where a request stopped. Process lookup holds an
// OSStatus; the remaining fields hold CGError values.
typedef struct {
    int32_t process_lookup;
    int32_t set_front_process;
    int32_t key_window_down;
    int32_t key_window_up;
} KFWFocusReport;

// Reports whether the private SkyLight focus symbols resolve on this macOS release.
KFWStatus KFWGetFocusAvailability(void);

// Focuses one WindowServer window without raising every window owned by its process.
// Returns false when the private compatibility symbols are unavailable or reject the request.
// `report` may be NULL.
bool KFWFocusWindow(pid_t process_id, uint32_t window_id, KFWFocusReport *report);

// Reports whether the private exact Accessibility-element-to-window-id mapping resolves.
bool KFWAccessibilityWindowIDAvailable(void);

// Writes the WindowServer id behind an Accessibility window element. Returns false when the
// private symbol is unavailable or the element has no backing window. Thread-safe.
bool KFWGetAccessibilityWindowID(CFTypeRef element, uint32_t *window_id);

#endif
