# Architecture decisions

Architecture decision records capture decisions that future contributors need
to understand before changing a stable boundary. They are public because they
describe the code that is already accepted into the repository; they are not
feature roadmaps or internal delivery plans.

Create a record before merging a change that introduces or materially changes:

- a persisted schema or import/export format;
- a macOS permission, network request, or privacy boundary;
- raw multitouch or exact-window compatibility behavior;
- input suppression, callback work, concurrency, or cancellation semantics;
- signing, updating, release, or branch-governance policy;
- a Swift target or dependency direction.

Copy [the template](0000-template.md), assign the next four-digit number, and
keep the decision focused. Small fixes, ordinary UI refinements, tests, and
behavior-preserving refactors do not require a record.

## Records

| ADR | Decision | Status |
|---|---|---|
| [0001](0001-positive-only-gesture-teaching.md) | Use positive-only custom-gesture teaching | Accepted |
| [0002](0002-capture-first-gesture-inference.md) | Infer custom gestures from the first recording | Accepted |
| [0003](0003-gesture-configuration-schemas-21-24.md) | Persist calibration and custom gestures in configuration schemas 21–24 | Accepted |
| [0004](0004-recognizer-and-calibration-algorithm-version-2.md) | Require requalification after recognizer and calibration algorithm changes | Accepted |
| [0005](0005-core-keyboard-trigger-engine-and-input-safety.md) | Match keyboard shortcuts in a Core trigger engine with one reset path and Secure Input awareness | Accepted |
| [0006](0006-action-library-and-schema-25.md) | Add the action library through a Core catalog and configuration schema 25 | Accepted |
| [0007](0007-export-format-and-backup-browser.md) | Export settings as keyflow-export-v1 and add a backup browser | Accepted |
| [0008](0008-per-app-rules-and-suspension.md) | Limit shortcuts to apps and pause KeyFlow in chosen apps | Accepted |
| [0009](0009-window-layouts.md) | Move the focused window with layout actions | Accepted |
| [0010](0010-action-sequences-and-insert-text.md) | Run named action sequences and insert text | Accepted |
| [0011](0011-keyflow-url-scheme.md) | Accept opt-in keyflow:// links for sequences, pause, and resume | Accepted |
| [0012](0012-beta-update-channel.md) | Offer a beta update channel through GitHub prereleases | Accepted |
| [0013](0013-hyper-key.md) | Make Caps Lock a Hyper modifier through a HID key mapping | Accepted |
| [0014](0014-modifier-taps-and-key-repeat.md) | Run shortcuts from modifier taps and repeat held Press Keys shortcuts | Accepted |
