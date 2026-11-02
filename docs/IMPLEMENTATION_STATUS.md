# Implementation Status

Updated: 2026-11-03
Source version: `0.2.0` (`9`), unreleased
Latest published release: `0.1.7`

This document describes the source tree. Gesture Studio, custom gestures,
trackpad calibration, and configuration schemas 21–24 are new in 0.2.0 and are
not in the published 0.1.7 release; see the [changelog](../CHANGELOG.md).

## Completed vertical slice

| Area | Current implementation |
|---|---|
| App shell | Native SwiftUI/AppKit macOS app, configurable template-style menu-bar icon, menu-bar controller, application-delegate-owned headless startup so Launch at Login initializes mappings without opening the main window, a single-instance lock (a second copy explains and quits), and configuration alerts shown in whichever KeyFlow window is frontmost |
| Keyboard capture | Quartz session event tap for global key-down chords |
| Keyboard behavior | Command/Option/Control/Shift/Fn matching and optional suppression. A shortcut must include ⌘, ⌃, or ⌥ unless it is F1–F20; recording stops after 15 seconds or when KeyFlow resigns active. The event tap never waits on the main actor or the recognition queue: physical-click consumption is read from a lock-protected decision, and each consumed mouse-down is paired with exactly one mouse-up. |
| Trackpad | Runtime-loaded raw-contact bridge that opens every multitouch trackpad (Magic Mouse excluded) with per-device health checks and one owning trackpad per touch lifecycle; mode-aware pre-Swift filtering with boundary-only capture for click-only counts; freshness-checked physical-click consumption with a bounded hand-back of clicks whose custom candidate failed; 3/4/5-finger fixed taps and clicks; continuous 4/5-finger volume sweeps; a persistent four-finger switcher gesture with baseline-relative two-axis navigation; an exclusive 1–5-contact Live Touch visualizer; bounded non-executing capture-first creation that infers a supported contact, movement, transform, release-order, or custom-path family after full lift and then performs automatic replay/conflict qualification; deterministic 32-point position-independent centroid-shape matching with optional scale normalization and full-circle optimal rotation alignment; qualified two/three-stage sequence composition; and exclusive Quick enabled-family or Full 22-trial trackpad calibration that can tune thresholds in both directions, with deterministic replay, negative-reaction tuning evidence, safe-default fallback, and live diagnostics. Input recovery restarts the keyboard tap and the raw provider after wake, trackpad attach, and permission grants, with a periodic health check |
| Actions | Keyboard shortcuts launch a selected app. Fixed gesture features provide Core Audio volume changes with a KeyFlow Sound Bar, mute/unmute, media play/pause, full/interactive screenshots that preserve the macOS target with an optional copy to the macOS screenshot folder or a custom folder (no copy when macOS already saves there; Screen Recording needed for non-file targets), and interactive window switching. Native screenshot file-copy waiting is event-driven rather than polled. Legacy URL/text action values remain decodable for recovery but are not offered by the editor and fail closed as keyboard mappings. |
| Window switcher | Five-column adaptive grid, app icons, 32 MB demand-driven thumbnail cache (120 s after capture, cleared without Screen Recording) with serialized ScreenCaptureKit refresh, selected-first batched preview updates, hysteretic two-axis selection with a 0.25×–2.5× speed multiplier and edge auto-repeat instead of wraparound, system-shell filtering, standard-window or all-open-app discovery on a background queue including minimized and hidden-app windows, application-only cards for windows that cannot be identified unambiguously, a 300 ms wait for a list still loading at release, exact Accessibility-to-window-id pairing with a geometry fallback, a 0.25 s per-app Accessibility messaging timeout, gated private SkyLight focus with a public activation fallback, a selected-title caption for small cards, and closing on sleep or session switch |
| Editor | Stable two-state keyboard shortcut split view with application-derived titles, an application-only inspector, aligned fixed-gesture surfaces with exclusive trigger ownership, and a dedicated Gesture Studio. Studio provides Live Touch, capture-first custom creation with no preset-pattern or negative-capture stage, independent position/size/full-360° path controls, a per-path 50–99% match-score slider during creation and direct editing, a visible learned-pattern explanation, per-attempt measurements, automatic positive-example replay, explicit between-attempt confirmation, release-time shape similarity with its saved pass threshold, exact blocking-conflict guidance, qualified two/three-stage sequence composition, compatible action assignment, direct saved-recognizer editing without a user-facing completion-time control (recognition edits save the gesture as Needs Retest; name and action edits keep its qualification), atomic re-teaching for single-stage gestures, and Library save/edit/enable/duplicate/delete operations (including deletion recovery for legacy-invalid entries), plus a non-executing saved-gesture Test Lab that requalifies gestures needing a retest. Studio holds input only while its window is frontmost, and Live Touch, Test Lab, and the sequence builder restart input automatically (bounded) after Resume or when the trackpad returns. Requalification is not blocked by conflicts a gesture already had. Trackpad Calibration and Window Switcher retain dedicated editors and live previews. |
| Runtime | Immutable compiled snapshots, versioned immutable calibration thresholds, lifecycle-safe threshold replacement, and fail-closed custom-definition compilation for single-stage, shape, and bounded compound gestures. Shape recognition remains possible with zero synthetic progress while contacts are down, ignores learned drawing speed, then performs one bounded canonical comparison and, when enabled, one optimal full-circle rotation alignment on complete lift; the fixed stage limit remains only a safety bound. Test Lab computes its similarity presentation outside the normal input callback. Static analysis excludes the edited definition itself, compares whole stage sequences (a shared prefix is a warning), checks every stage against KeyFlow and macOS gestures using direction cones, compares compatible direction/threshold and shape-template acceptance regions, treats unprovable cross-family or mixed-transform interactions as warnings, and blocks only proven overlaps. One physical contact lifecycle is owned by whichever built-in or custom recognizer acts first, so it never runs both. Custom-gesture qualifications from recognizer algorithm 1 compile to nothing until Test Lab requalifies them. Normal raw input uses exact contact-count demand, a capacity-eight coalescing mailbox, off-main serial recognition, irrelevant-count fast paths, display-rate continuous publication, and fail-open overflow cancellation with final-release preservation. Enabled, qualified custom definitions capture one snapshot generation for the full contact lifecycle and dispatch their assigned action exactly once away from the input callback. Native gestures remain available until a match commits by default; an explicitly configured early reservation is limited to one exact finger-count/start-zone owner and fails open when suppression is unavailable or ambiguous. |
| Safety | Fail-open capture, pause switch, recorder pause, synthetic-event marker |
| Data | Schema-24 JSON, legacy migration, optional versioned calibration profiles (profile/algorithm version 2), and bounded custom-gesture definitions with typed validation, explicit verification level, per-shape match requirements, and a Needs Retest state. Undecodable or unsupported gestures and an unusable calibration profile are kept verbatim and reported as unavailable items. Edits are coalesced (about 0.75 s) into ordered atomic writes that are flushed before quit or relaunch; writes take a cross-process lock and refuse revisions written by another process. Storage keeps up to ten rate-limited routine backups plus the three most recent pre-migration copies, recovers the newest decodable backup when the primary is missing or cannot be decoded (renaming a damaged file instead of deleting it), shows a recovery notice, and enters a read-only mode with Retry, Restore, and Reset when loading fails. Calibration stores derived thresholds and aggregate quality metadata only; raw touch frames are never persisted. |
| Permissions | Accessibility (required for keyboard shortcuts) and Input Monitoring controls, plus optional Screen Recording for window thumbnails and non-file screenshot copies; Request Access shows the macOS prompt once, then opens System Settings |
| Diagnostics | Bounded in-memory activity, unified logging with user-derived values marked private, and privacy-redacted export with configuration storage state (schema, load/save/recovery outcome, unavailable item count) and aggregate normal-gesture capture/recognition pressure counters but no raw touch data |
| Packaging | Universal builds, stable local signing, a polished drag-to-Applications local DMG, Developer ID/notarization/stapling automation, privacy manifest, machine-readable manual-update policy, and ZIP/mounted-DMG qualification |
| Quality | Strict formatter, warnings-as-errors, bundle verification, checksum-pinned workflow/secret auditing, GitHub CI, and a release workflow designed for a protected production environment |
| Tests | Core, app-model, integration, performance-budget, and SwiftUI render suites cover Codable, schema migration, atomic custom-gesture Library persistence and legacy-invalid deletion recovery, creator/action save, bounded recording, capture-first inference for straight/diagonal movement, custom paths, scale, rotation, tap, hold, click, and sequential lift, repeated-pattern rejection, direct positive-example qualification, exact release-order recognition, shape matching, deterministic derivation, shape invariance, compound composition/order/timeout/cancellation, non-executing Studio routes, Quick/Full calibration planning, 1–5-contact custom-gesture execution, partial-release lifecycles, tap/click separation, late suppression, explicit early reservation, calibration analysis/replay/persistence, automatic shortcut naming, menu-bar icon availability, production/minimum window layouts, recovery, trigger conflicts, fixed 3/4/5-finger behavior, window selection, platform-service orchestration, cache lifetime, event-driven screenshot waiting, compatibility policy, and hot-path budgets |

## Known limitations

- Only simple key-down chords are recognized; sequences, hold/tap, repeat, modifier-only, and Hyper Key are not implemented yet.
- Fixed 3/4/5-finger tap/click features, 4/5-finger volume adjustment, and Gesture Studio definitions use an isolated raw-contact compatibility provider. Live Touch and neutral calibration observe one through five contacts. Gesture Studio supports qualified discrete one-to-five-finger primitive, shape, and two/three-stage compound definitions. One- and two-finger definitions are late-suppression only, carry explicit native-gesture conflict warnings, and cannot own continuous actions; TipTap, Magic Mouse touch, and arbitrary unbounded gesture programs are not implemented.
- Mappings are global. Application/window/device-specific contexts are not implemented yet.
- Each mapping runs one action. Action sequences, conditions, variables, cancellation, and concurrency policies are not implemented yet.
- Mouse buttons, scroll remapping, window management, scripts, clipboard history, import/export, and a backup browser remain roadmap work. Automatic updates are deliberately excluded from this machine-verified manual-update release policy.
- The raw contact provider loads an undocumented Apple framework and is therefore experimental, direct-download only, and subject to the compatibility release gate.
- The local package uses a self-signed development identity. Public distribution requires the owner's Apple Developer identity, registered bundle ID, notarization credentials, and update-feed keys.
- Platform integrations that depend on TCC, physical trackpads, Core Audio, ScreenCaptureKit, sleep/wake, and exact-window activation still require the release-candidate hardware matrix; unit tests do not replace that gate.

## Verification

Every push and pull request to `main` or `dev` runs these gates in CI on an
explicitly selected Xcode 26; a commit is releasable only when all of them pass
(see [GitHub production controls](GITHUB_PRODUCTION_CONTROLS.md)):

- `Scripts/validate.sh`: architecture, documentation, and test-quality audits,
  strict formatting, the complete test suite, a warnings-as-errors release
  build, script and property-list linting, and the production metadata audit.
- The functional suite under AddressSanitizer and under ThreadSanitizer. The
  wall-clock budget tests (named `performanceBudget…`) run only in the normal,
  uninstrumented suite so instrumentation cannot invalidate their timing.
- Line-coverage floors of 60% across `Sources` and 87% for `KeyFlowCore`,
  measured as described in [Building](BUILDING.md#coverage). Current figures
  are in the coverage report attached to each CI run.
- arm64 and x86_64 release executables combined into a verified universal
  binary, an ad-hoc-signed bundle that passes strict code-signature,
  privacy-manifest, property-list, license-resource, ScreenCaptureKit
  purpose-string, and bundle validation, a three-second packaged-app launch
  with an isolated home (`CFFIXED_USER_HOME`), and a ZIP/mounted-DMG round
  trip. The ad-hoc bundle is not a public distribution artifact.

Test totals are not recorded here because they change with almost every pull
request; [Building](BUILDING.md#tests) shows how to count them.

## Planning boundary

This document reports shipped behavior and known limitations only. Unreleased
implementation sequencing is intentionally maintained outside the public
repository. Proposed public work should be discussed in an issue before a
large pull request is started.
