# KeyFlow product direction

Updated: 2026-12-11
Latest published release: `0.6.0` (`13`)
Source version: `0.7.0` (`15`), unreleased
Distribution target: signed direct download with in-app updates for macOS 15 or later

This document describes the product principles behind the shipped code. It is
not a release schedule or a commitment to unreleased features.

## Product direction

KeyFlow is a local-first macOS shortcut and input-customization utility. Its
goal is to make frequent keyboard, trackpad, audio, screenshot, and
window-switching workflows faster without turning input handling into an
opaque or unsafe background service.

KeyFlow is not intended to reproduce another product's identity, interface, or
proprietary presets. It develops its own focused workflows and architecture.

## Product principles

1. **Input remains predictable.** A failure must not trap or indefinitely
   suppress normal keyboard or pointer input.
2. **The input path stays small.** Event callbacks perform bounded
   normalization and matching, then dispatch work elsewhere.
3. **Power is explicit.** Permissions and experimental compatibility features
   are disclosed where users enable them.
4. **Configuration remains local.** KeyFlow has no account, advertising,
   analytics, telemetry, or cloud requirement.
5. **Recovery is built in.** Configuration writes are atomic, backups are
   bounded, corrupt state is recoverable, and all mappings can be paused.
6. **Capabilities ship only when they are supportable.** Roadmap items do not
   appear in the editor until their runtime, migration, privacy, and failure
   behavior are implemented.

## Latest published release

KeyFlow `0.6.0` provides:

- global keyboard chords that run an action from the action library;
- optional suppression of the original keyboard shortcut;
- conflict-safe three-, four-, and five-finger tap/click features;
- continuous four- and five-finger volume adjustment;
- independent Sound Bar appearance and behavior settings;
- native full-screen and interactive screenshots with optional additional
  file copies;
- a persistent four-finger, two-axis window switcher;
- optional Screen Recording-backed window previews;
- menu-bar controls, optional Dock visibility, and launch at login;
- local schema-versioned configuration with rolling backups;
- privacy-redacted diagnostics and bounded in-memory activity;
- Gesture Studio custom gestures, Live Touch, and a non-executing Test Lab;
- Quick and Full trackpad calibration;
- signed, verified in-app updates from GitHub Releases;
- a sidebar main window with an Overview page and a first-run welcome guide;
- a notice when another app's Secure Input hides key presses from shortcuts;
- an action library for shortcuts and custom gestures, an emergency pause, and
  Backups and Transfer;
- window layouts, per-app shortcuts, pausing in chosen apps, and the Trigger
  Inspector;
- sequences, Insert Text, and opt-in keyflow:// links.

The exact supported behavior and limitations are maintained in
[Features](FEATURES.md) and [Implementation status](IMPLEMENTATION_STATUS.md).

## Platform boundary

Keyboard capture, event synthesis, accessibility control, Core Audio, and
ScreenCaptureKit use documented macOS APIs.

Global raw finger-contact recognition is different: macOS does not expose a
stable public API for arbitrary system-wide trackpad contacts. KeyFlow isolates
that capability behind a runtime-loaded compatibility bridge and labels it
experimental. It must:

- never require root access, a kernel extension, or disabling SIP;
- fail open when the framework, symbols, device, or compatibility policy are
  unavailable;
- leave keyboard shortcuts and normal pointer behavior usable;
- remain direct-download only unless Apple provides an appropriate supported
  path;
- pass the physical matrix in
  [Multitouch compatibility](MULTITOUCH_COMPATIBILITY.md) before being called
  stable.

## Public planning policy

The public repository documents current behavior, known limitations, stable
architecture boundaries, and contribution requirements. Detailed feature
sequencing, prototypes, estimates, and release-owner evidence are maintained
outside the public tree because they change frequently and can be mistaken for
product commitments.

Potential features become public when they need community discussion, at which
point they should be represented by a focused issue or proposal. A merged
feature is documented in the feature guide, implementation status, changelog,
and release notes.

## Explicit non-goals

KeyFlow will not require or ship:

- a kernel extension, root daemon, or SIP bypass;
- hidden input recording or a keylogging history;
- automatically uploaded clipboard, screenshot, window, or input content;
- arbitrary downloaded native plug-ins;
- a promise to override Secure Input, FileVault, the login window, or other
  protected macOS surfaces;
- a pixel-for-pixel copy of another application's product design.

## Architecture requirements

The current architecture remains the base for future work:

- `KeyFlowCore` owns configuration, validation, migration, matching, and
  deterministic policies.
- `KeyFlowApp` owns SwiftUI/AppKit presentation and macOS integrations.
- Native compatibility bridges remain small, runtime-checked, and isolated
  from configuration, networking, and UI.
- Input callbacks do no disk, network, UI, screenshot, audio, or action work.
- New effects sit behind injectable boundaries and return typed failures.
- Configuration schema changes include migration and recovery tests.

See [Architecture](ARCHITECTURE.md) for the enforced repository boundaries.

## Quality and privacy requirements

A capability is ready only when it includes:

- user-facing behavior and failure-state documentation;
- deterministic domain and migration tests;
- appropriate macOS integration or physical-hardware qualification;
- accessibility labels and keyboard operation for its settings;
- privacy classification and redacted diagnostics;
- bounded memory, concurrency, and callback behavior;
- a disable, fallback, or recovery path;
- release notes when the change affects users or permissions.

The current performance expectations are documented in
[Performance qualification](PERFORMANCE.md).

## Contributions

Focused bug fixes, tests, accessibility improvements, documentation, and
performance work are welcome. Open an issue before implementing a large
capability so its user workflow, platform support, and safety boundary
can be agreed before substantial code is written.

See [Contributing](../CONTRIBUTING.md) for the development workflow.
