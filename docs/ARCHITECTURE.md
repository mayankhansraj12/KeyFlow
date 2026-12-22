# Architecture

## Repository boundaries

```text
Sources/
├── KeyFlowApp/
│   ├── Application/       lifecycle, observable state, runtime coordination
│   ├── DesignSystem/      tokens and reusable SwiftUI components (no app state)
│   ├── Features/          SwiftUI feature surfaces
│   ├── Platform/          direct macOS integration
│   │   ├── Actions/
│   │   ├── Audio/
│   │   ├── Input/
│   │   ├── Screenshots/
│   │   └── Windows/
│   └── Services/          application presentation, permissions, login items, diagnostics
├── KeyFlowCore/           portable domain, validation, migration, repository
│   ├── Application/       app-wide persisted preferences
│   ├── Configuration/     configuration root and schema ownership
│   ├── Gestures/          gesture settings and deterministic recognition
│   ├── Input/             keyboard trigger index, trigger engine, and modifier taps
│   ├── Mappings/          triggers, actions, mappings, and validation
│   └── WindowSwitcher/    switcher and shared overlay preferences
├── KeyFlowMultitouchBridge/
│                          isolated undocumented touch ABI boundary
└── KeyFlowWindowServerBridge/
                           isolated SkyLight focus and Accessibility window-id
                           compatibility boundary (symbols looked up at run time)

Tests/
├── KeyFlowCoreTests/
└── KeyFlowAppTests/
```

`KeyFlowCore` must not import AppKit, Cocoa, Carbon, SwiftUI, ApplicationServices, CoreGraphics, Quartz, QuartzCore, ServiceManagement, ScreenCaptureKit, AVFoundation, CoreAudio, AudioToolbox, IOKit, or either platform bridge, in any import form (with attributes such as `@preconcurrency`, an access level, or a scoped `import struct Module.Symbol`). Only `RawMultitouchProvider.swift` and `WindowCatalog.swift` may import their respective bridge; tests may not import a bridge directly. `KeyFlowApp` may depend on Core and the bridges. `KeyFlowApp/DesignSystem` takes plain values and bindings only: it must not use `AppModel` or import `KeyFlowCore`, so every page can share it. The bridges must not know about mappings, actions, persistence, networking, or UI.

## Runtime flow

0. A process-lifetime lock beside the configuration lets only one KeyFlow process start its input engines; a second copy explains this and quits.
1. The repository loads and migrates the configuration. When the primary file cannot be decoded (it is renamed aside, never deleted) or is missing, it restores the newest decodable backup; any other load failure leaves the app running in read-only mode until the user retries, restores, or resets.
2. The app compiles enabled, valid mappings into an immutable `RuntimeSnapshot`.
3. Keyboard and trackpad adapters normalize input and match against the current snapshot.
4. The keyboard event-tap callback performs bounded matching only and never waits on the main actor or the recognition queue. Events KeyFlow posted itself pass first. Key events go through the Core `KeyboardTriggerEngine`, which looks the chord up in the snapshot's prebuilt `KeyboardTriggerIndex` and remembers which keys it swallowed; one reset path clears that state when the tap is disabled, KeyFlow pauses or stops, or Secure Input turns on ([ADR 0005](decisions/0005-core-keyboard-trigger-engine-and-input-safety.md)). Modifier changes are in the tap's mask only while the snapshot has a modifier-tap rule: when that need changes, the tap thread installs a new tap and then removes the old one. They always pass through, and a recognized tap runs only after a last check for Secure Input and other recent input ([ADR 0014](decisions/0014-modifier-taps-and-key-repeat.md)). For clicks, whether a physical click is consumed is read from a lock-protected decision that routing and recognition publish ahead of time. That decision fails open while frames are still queued or the newest processed frame is more than 50 ms old, unless a custom gesture already won. A click consumed for a custom candidate that then fails with nothing having acted is handed back (original location and click count) only within 0.5 s, with the pointer within 4 points and no other input in between; fixed click mappings and calibration never hand clicks back. Action execution is dispatched away from the callback.
5. `AppRuntimeController` joins the input adapters and publishes matches/status to `AppModel`.
6. `ActionExecutor` performs macOS effects and reports a bounded, redacted result to the UI.

Enabled, qualified custom gestures are compiled into their own immutable
generation within the runtime snapshot. A contact lifecycle captures exactly
one generation, performs bounded feature extraction and arbitration, and
dispatches at most one immutable execution request after commitment or final
release. Ambiguity, invalid contact identity, snapshot replacement, pause, or
cancellation executes nothing and unlocks normal input no later than full
release. A built-in and a custom gesture never both act on one contact
lifecycle: whichever recognizer acts first owns that lifecycle until release.
A custom gesture consumes a physical click only while a live candidate accepts
that click.

Custom gestures preserve native macOS behavior until commitment by default.
An explicit early-reservation definition must prove one exact finger count and
one initial 3×3 surface zone. The runtime precomputes those owners when the
snapshot changes and suppresses only while a unique owner remains possible and
the event tap is healthy; every error path fails open.

Gesture calibration, Live Touch, creation recording, and Test Lab temporarily
replace normal gesture routing with one exclusive, non-executing session. Raw
frames are reduced to bounded metrics and examples, analyzed off the input
callback, and discarded after review. A successful atomic calibration save
publishes a versioned immutable threshold snapshot. A qualified Library save
persists only derived gesture parameters and, for shapes, a bounded normalized
centroid template. Cancellation or failure restores normal routing without
applying partial state.

Saving settings does not end an exclusive session: the new snapshot is
installed for normal mode and takes effect when the session ends. Pause, stop,
sleep, and loss of the raw provider do end it, and the session's owner is
notified. Gesture Studio holds its session only while its window is frontmost,
and physical clicks pass through unless an armed recording or test expects a
click with that finger count. Calibration releases routing after its last
capture, so analysis, review, and saving never hold input; sleep, screen lock,
a user switch, minimizing the window, a runtime interruption, or two minutes
without the requested contacts end the session.

Saved-gesture editing retains the definition identifier, action, and user
ordering. Supported finger count, coexistence, path invariance, and the
per-shape match requirement can be changed directly from the Library; any such
recognition edit saves the definition as Needs Retest, which compiles to
nothing until Test Lab writes a new qualification. Name and action edits keep
the qualification. Duration caps remain internal lifecycle safeguards rather
than user inputs. A direct edit compares only conflicts introduced by
the candidate, so the definition cannot conflict with itself and an unchanged
legacy conflict does not masquerade as a new edit failure. Re-teaching is a
separate operation, available for single-stage definitions, for replacing the
learned family or recovering shape information discarded by prior
normalization. In both paths, only a successful
atomic configuration save replaces the old definition and publishes a new
immutable compiled generation; cancellation, validation failure, or a stale
revision cannot partially alter live recognition.

Shape gestures remain undecided while the trace is incomplete. The runtime does
not publish path length as confidence because an unfinished path can still
become many shapes. One bounded canonical comparison runs on full release.
Geometry is mapped with the trackpad's surface aspect ratio, so paths are
compared in physical proportions, and the match distance is measured relative
to the template's own extent in every invariance mode.
Shape canonicalization always removes trackpad position. Size and orientation
normalization are independent persisted choices and are presented as separate
plain-language controls in Gesture Studio. Rotation-invariant paths retain a
learned reference orientation and use one bounded least-squares optimal 2D
rotation on release. This aligns the complete path across the full 360° without
discrete angle steps or a noise-sensitive farthest-point anchor.
Non-executing Test Lab sessions may then derive a continuous similarity value
from that complete in-memory trace. The normalized path template and explicit
pass threshold (50–99% for gestures created or edited in 0.2.0) are persisted
per gesture; raw traces and the result of an
individual test are not. Similarity is not computed in the native input callback.
Free-form path derivation does not learn completion speed; it assigns the fixed
bounded stage safety cap. Temporal primitive families retain their explicit
duration semantics.

Gesture Studio is capture-first. After the first complete recording releases,
a bounded deterministic analyzer classifies its contact lifecycle, centroid
trajectory, direction, scale, rotation, and release ordering into a supported
runtime family. Path, direction, scale, rotation, and stationary time are
measured only from frames in which every finger is down, and transform features
re-anchor the remaining contacts when one lifts, so a lift never adds motion. Subsequent positive examples must match that inferred intent.
The derived draft is replayed against the accepted examples and passed through
the conflict analyzer. Ordinary creation contains neither a preset-pattern menu
nor a negative-capture stage. Persisted definitions retain the same primitive
format, so existing gestures and historical verification metadata remain
compatible. Inference and derivation run off the native touch callback, and all
examples remain in memory only for the active Studio session.

Calibration safety controls are labelled evidence. A reaction from the current
recognizer during stillness or diagonal motion is retained for deterministic
candidate replay; it is not retried as a malformed capture. A candidate may be
applied only when every intentional control passes and every negative control is
rejected. If no bounded candidate meets that condition, nothing is applied: the user
can keep the current settings or explicitly remove a saved calibration, and the
analysis failure is not attached to the last recorded trial.

The native bridge opens every multitouch trackpad (Magic Mouse families
excluded, with the default device as a fallback). The trackpad a touch
lifecycle starts on owns it until release, frames from other trackpads are
ignored meanwhile, and each frame carries its own trackpad's proportions.
Implausible-frame shutdown and start checks are per device; the provider stops
only when no usable device remains.

The native bridge applies an exact mode-aware capture policy compiled from the
enabled fixed and custom definitions. The policy is applied before every
provider start, and pausing switches capture off. Normal operation subscribes
only to the required contact counts. A count used only by built-in click
triggers forwards just a lifecycle's first frame, count changes, and release.
Stationary frames remain filtered unless an enabled Hold or physical-click
stage needs them.
Live Touch and calibration start at one contact and sample stationary frames
at a 60 Hz ceiling. Once a lifecycle starts, every partial
release frame and the final zero-contact release are forwarded so recognition
cannot lose release order or remain latched. Returning from an exclusive route
locks normal matching until all contacts have lifted.

One- and two-finger custom definitions are intentionally narrower than the
general engine. They may execute qualified discrete actions with late
suppression and conflict warnings. They cannot request early reservation or a
continuous action lifecycle because those contacts normally own pointer,
scroll, zoom, rotation, and secondary-click behavior.

## Dependency rules

- UI code talks to `AppModel`, not directly to TCC, event taps, Core Audio, or persistence.
- Platform effects sit behind injectable protocols wherever application behavior needs tests.
- Configuration revisions are monotonic. Every save goes through `ConfigurationPersistence`, which coalesces edits, writes them in order, and refuses writes while the configuration is read-only; the repository refuses a revision written by another KeyFlow process. Stale asynchronous saves cannot replace newer state.
- Synthesized keyboard events carry a per-launch marker and bypass matching.
- Input interception fails open if the event tap cannot run.
- Diagnostics never include typed text, action values, or mapping names.

## Concurrency

- UI and application orchestration run on the main actor.
- Configuration persistence is serialized by an actor.
- The Quartz event tap owns a dedicated run-loop thread. Taps are created,
  replaced, and removed only there; a generation counter ends a stale thread.
- Its callback does no file, network, UI, or action work.
- Raw touch frames are copied into bounded value types before crossing into Swift concurrency.
- Normal raw frames enter a capacity-eight mailbox. It preserves the origin,
  latest movement, contact-count transitions, and final release; overflow
  cancels and locks until release without executing an action.
- A dedicated serial user-interactive queue owns fixed/custom normal
  recognition. Only contact changes, recognition state changes, bounded
  continuous updates, and terminal events cross to the main actor;
  progress-only custom-gesture updates do not.
- The window switcher reads WindowServer and Accessibility on a background
  queue for each session, so slow applications cannot block the main thread
  or KeyFlow's own windows from answering Accessibility. Activation stays on
  the main thread with a 0.25 s Accessibility messaging timeout. A window that
  cannot be identified exactly or matched unambiguously becomes an
  application-only card that activates only the application.

## Release boundaries

Development builds use an ignored local keychain and stable self-signed identity. Production builds use the universal-build release pipeline, signed with that same release certificate (whose designated requirement `ReleasePolicy.plist` pins) or with a Developer ID. Private keys, the update-signing key, and notarization credentials are accepted only through the macOS keychain, the ignored `.local-signing` folder, or protected CI secrets.

## Software updates

`KeyFlowCore/Updates` owns the portable part: the signed manifest format and
its verifier (Ed25519 via CryptoKit, field validation, trusted hosts), the
update modes, the daily schedule, and the decision whether a manifest is an
update for this build and macOS version. `KeyFlowApp/Services/Updates` owns the
platform part: `SoftwareUpdateController` (main-actor state machine and
scheduler), an ephemeral HTTPS-only `URLSession` transport with size limits,
the Security-framework code-signature checks, and `UpdateInstaller`, which
verifies the archive's SHA-256, extracts it with `ditto` on the installed
app's volume, re-checks identity and signature, and exchanges the bundles with
`renamex_np(RENAME_SWAP)`. Network and file work never runs on the input
callbacks or the main thread; the updater starts only in the copy holding the
single-instance lock, after input has started, and does nothing in
development, ad-hoc signed, or unpackaged builds.

What's New is separate from the updater and works for manual updates too.
`WhatsNewPolicy` in `KeyFlowCore/Updates` decides from build numbers whether
the bundled release notes are news; `WhatsNewController` records each launch
in user defaults and publishes that they are unseen. It shares
`OnboardingPolicy`'s decision, so the welcome guide and What's New never
appear together, and it never opens a window by itself.

## Parallel-development rules

- Add new domain behavior in feature-named files under `KeyFlowCore`; do not
  add unrelated declarations to an existing aggregate file.
- Add new application behavior under its owning `Features`, `Platform`, or
  `Services` directory. `Application` is reserved for composition and shared
  lifecycle state.
- Add new tests in a feature-named test file. Existing large regression suites
  are compatibility baselines, not destinations for unrelated coverage.
- Keep every new source file at or below 450 lines and every new test file at
  or below 700 lines. Existing exceptions are frozen at their recorded size in
  `Config/ArchitectureExceptions.txt`.
- Coordinate configuration schema changes serially and document the reserved
  version in the pull request.
- Record cross-boundary decisions under `docs/decisions/`.

`Scripts/audit-architecture.sh` enforces imports, native bridge ownership, and
file-growth budgets as part of normal validation.
