# Performance qualification

Updated: 2026-12-11

## Budgets

| Scenario | Candidate budget |
|---|---|
| Idle packaged app | under 1% CPU after the launch settles |
| Ordinary one/two-finger pointer use | no Swift raw-touch frames unless an enabled custom definition explicitly owns that exact count |
| Normal gesture recognition | exact configured contact-count capture; a count used only by built-in click triggers forwards only its first frame, count changes, and release; capacity-eight coalescing mailbox; recognition off the main actor; progress-only custom-gesture updates stay off the main thread; final release is never intentionally coalesced |
| Continuous volume gesture | immediate first accepted step; no repeated output-device discovery inside the 250 ms hot session |
| Window switcher launch | window list read on a background queue (Accessibility calls bounded by a 0.25 s per-app timeout) while the main thread stays free; the overlay appears with cached thumbnails or icons when the list arrives, and movement made meanwhile is applied then; expensive thumbnails remain asynchronous |
| Window navigation | no window re-enumeration or thumbnail capture per movement frame |
| Native screenshot waiting | event-driven directory notification; no periodic polling wakeups |
| In-memory thumbnails | 32 MB maximum and deadline-driven eviction 120 seconds after capture |
| Input health | one lightweight check every 15 seconds (every 5 seconds while the keyboard tap is not running) that refreshes permission state and restarts input that stopped; wake and device-change restarts are debounced |
| Keyboard shortcut matching | one dictionary lookup per key press through a prebuilt trigger index; no allocation, I/O, logging, or actor hop on the event tap thread |
| Gesture Studio creation | one bounded family/path inference after the first complete release, then one bounded replay per accepted example after derivation; no native-callback classification, training loop, or polling |

Keyboard matching has two tripwires: 100,000 mixed events through the Core trigger engine in under 200 ms, and 10,000 real key events through the event tap handler in under 200 ms in a debug build. Automated tests enforce a generous two-second ceiling for 50,000 combined input/navigation policy iterations and 10,000 cached Core Audio adjustments. Recognizer-update, arbitration, and calibration-capture budgets are checked on the fastest of several short runs: parallel tests and other processes slow some runs, while a real regression slows every run, the fastest included. On GitHub-hosted runners (`CI=true`), whose shared virtual machines vary by tens of percent between runs, these wall-clock budgets get a fixed threefold allowance. These are regression tripwires, not substitutes for Instruments measurements on release hardware.

Wall-clock budget tests are named with the `performanceBudget` prefix. They run
only in the normal, uninstrumented suite (`Scripts/test.sh all`). The
AddressSanitizer, ThreadSanitizer, and coverage runs use
`Scripts/test.sh functional`, which skips them, so instrumentation overhead
cannot invalidate a timing ceiling. Contributors can run only the timing
tripwires with `Scripts/test.sh performance`, and count them with
`swift test list | grep -c performanceBudget`.

The normal gesture worker records privacy-safe aggregate counts for received,
coalesced, processed, irrelevant, and published frames, plus mailbox overflows
and its high-water mark. They are included only when the user explicitly
exports diagnostics. Raw contacts, positions, paths, mappings, and action
values are never included.

## Instruments procedure

1. Build the packaged release candidate and quit other profiling utilities.
2. Launch KeyFlow normally for an idle trace. Launch with `KEYFLOW_PERFORMANCE_SIGNPOSTS=1` only for scoped interaction traces.
3. Record Time Profiler, Points of Interest, Core Animation, and Allocations traces for idle, volume, screenshot, and switcher scenarios.
4. Attribute `screencapture`, WindowServer, and ScreenCaptureKit work separately from the KeyFlow process.
5. Record average/peak CPU, first-response latency, frame pacing, allocations, and retained memory in the audit report with hardware and macOS build.

Signposts are disabled by default and are enabled with `KEYFLOW_PERFORMANCE_SIGNPOSTS=1`. They use the `app.keyflow.desktop` subsystem:

| Category | Intervals | Events |
|---|---|---|
| `Performance.Input` | `FrameDelivery`, `Recognition`, `MainActorDispatch`, `ClickDecision` | `FrameCoalesced`, `ClickPredictionStale` |
| `Performance.Audio` | `AdjustVolume`, `ToggleMute` | |
| `Performance.Screenshots` | `CaptureScreenshot` | |
| `Performance.Windows` | `EnumerateWindows`, `ActivateWindow`, `BeginSwitcher`, `FinishSwitcher` | |
| `Performance.Thumbnails` | `RefreshThumbnails` | |
| `Performance.Calibration` | `CalibrationCollect`, `CalibrationEvaluate`, `CalibrationAnalyze` | |
