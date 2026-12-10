# Multitouch compatibility policy

## Distribution decision

Four-finger raw contact recognition uses symbols loaded at runtime from Apple's undocumented `MultitouchSupport` framework. This provider is experimental and intended for signed, notarized direct distribution. It must not be represented as Mac App Store compatible or guaranteed across macOS updates.

The app never asks users to disable SIP, install a kernel extension, run as root, or load third-party native plug-ins.

## Isolation and fallback

- All undocumented ABI declarations remain inside `KeyFlowMultitouchBridge`.
- Availability and required symbols are checked at runtime. KeyFlow opens every multitouch trackpad in the device list (`MTDeviceCreateList`), skipping Magic Mouse families, and falls back to the system default device when the list is unavailable or contains no trackpad. The start status is checked for each device.
- The trackpad a touch lifecycle starts on owns it until every contact lifts; frames from other trackpads are ignored meanwhile. Each frame carries its own trackpad's proportions.
- Framework, symbol, device, start, frame-format, and policy failures are distinguished in the Permissions UI and redacted diagnostics. A missing trackpad reads "Unavailable — No compatible trackpad found".
- `KEYFLOW_DISABLE_RAW_MULTITOUCH=1` disables the raw provider without disabling keyboard shortcuts. It is read again on every provider start and restart.
- The provider runs only on macOS major versions the compatibility policy has validated (15 through 27 in this source tree). A newer major version keeps it off, reported as "Not yet validated on macOS N", unless the user opts in with `defaults write app.keyflow.desktop multitouch.allowUnvalidatedOperatingSystem -bool true`.
- A source-controlled OS-build deny list provides an emergency gate in the next signed build.
- Failure to load or start the provider leaves keyboard mappings and public AppKit gestures operational.
- Raw frames contain geometry only. A frame that reports more than 32 contacts, or otherwise implausible data, is dropped whole. 16 consecutive implausible frames from one trackpad disable that trackpad; the provider stops, until KeyFlow relaunches, only when no usable trackpad remains.
- A contact count used only by built-in click triggers forwards only a lifecycle's first frame, its contact-count changes, and its release. Counts used by a custom gesture with a physical-click or Hold stage also forward still frames, at no more than 60 Hz.
- KeyFlow suspends input before sleep and restarts the provider after wake, a session switch, or a trackpad being attached; a late or failed start is retried. These paths are implemented in code and still need the physical qualification below.
- The provider has no access to configuration storage, action execution, networking, or UI.
- Live Touch and calibration may observe one through five contacts. Normal operation subscribes only to exact contact counts required by enabled fixed or custom definitions; stationary frames are forwarded only for calibration or an enabled Hold definition. A started lifecycle always forwards partial and final release frames, including when its capture policy changes while contacts remain down.
- Fixed-feature suppression is active only for the exact configured contact count and applicable mapping, and is decided once per native gesture stream rather than per event. After a partial lift, the recognized contact count decays to the remaining count 150 ms later, so a later click or pinch with the remaining fingers is classified by what is actually on the trackpad. A custom gesture consumes a physical click only while a live candidate accepts that click and recognition is current: while frames are still queued, or the newest processed frame is more than 50 ms old, the click passes to macOS unless a custom gesture has already won. If the candidate then fails with nothing having acted, the click is handed back at its original location and click count, only within 0.5 s, with the pointer within 4 points, and with no other input in between; this never applies to fixed click mappings or calibration. Custom gestures preserve native behavior until commitment by default. An explicitly enabled early reservation requires one exact finger count, one initial 3×3 surface zone, one unique owner, and a healthy event tap. Input otherwise fails open.
- One- and two-finger custom gestures are limited to qualified discrete actions with late suppression. They cannot reserve early or drive continuous actions, and their editor surfaces native pointer, click, scroll, zoom, and rotation conflicts.
- `KEYFLOW_DISABLE_WINDOW_SERVER_FOCUS=1` disables the separate private
  SkyLight window-focus path; the switcher then uses public application
  activation and Accessibility focus only.
- Gesture Studio copies only bounded processed features into its exclusive
  inspection route. Capture-first family inference, repeated-example
  validation, and shape matching run only after projection and complete lift.
  No classification or shape comparison is added to the native raw-touch
  callback.

## Release compatibility matrix

Each production candidate must record pass/fail results for:

| Environment | Required coverage |
|---|---|
| Apple silicon laptop | Oldest supported macOS and current macOS |
| Intel laptop | Oldest supported macOS and current macOS |
| Apple Magic Trackpad | USB and Bluetooth where available |
| System gestures | Mission Control/App Exposé configured for three and four fingers |
| Lifecycle | Login launch, sleep/wake, lock/unlock, fast user switching |
| Permissions | Fresh install, upgrade, permission revoke/regrant, moved app bundle |
| Input stress | Rapid gestures, palm/extra contact, gesture cancellation, pause/resume |

Required outcomes:

- Four-finger taps fire once.
- Vertical sweeps emit incremental events without runaway repeats.
- Horizontal sweeps open one persistent switcher, update its blue selection while contacts remain down, and activate exactly one window on release.
- Opposite/horizontal movement does not fire a vertical mapping.
- Mission Control or another system gesture is not triggered when KeyFlow successfully consumes its mapped four-finger gesture.
- A default custom gesture does not suppress the corresponding native gesture before it commits. An explicitly reserved gesture suppresses only in its configured finger-count/start-zone domain and releases suppression on ambiguity, cancellation, pause, permission loss, or provider failure.
- If suppression is unavailable, KeyFlow reports degraded behavior instead of claiming full success.
- Provider failure never prevents normal keyboard or mouse use.

## Ship gate

Do not label raw gestures stable until the matrix passes on physical hardware. A macOS beta or update that changes the private ABI blocks the raw provider for that OS until revalidated. Keyboard shortcuts and public gestures may still ship with raw gestures marked unavailable.

A remote compatibility service is intentionally not part of this release; a
compatibility change ships as a new release through the in-app updater. Until a separately reviewed implementation is
qualified, raw gestures remain explicitly experimental and compatibility is
controlled by the bundled policy in each release.
