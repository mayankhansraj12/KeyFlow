# KeyFlow 0.5.0

Released 2026-12-11. KeyFlow 0.5.0 adds window layouts, per-app shortcuts,
pausing in chosen apps, and the Trigger Inspector. The previous release is
[KeyFlow 0.4.0](RELEASE_NOTES_0.4.0.md).

## Highlights

- **Window layouts.** Snap the focused window to halves, quarters, thirds, or
  two thirds, maximize or center it, restore it, or move it to another display,
  from a shortcut or a custom gesture. One click adds recommended ⌃⌥ shortcuts
  wherever their keys are free.
- **Per-app shortcuts.** Limit a shortcut to some apps or exclude apps, so the
  same keys can do different things in different apps.
- **Pause in These Apps.** KeyFlow steps aside while a game, virtual machine,
  or remote desktop is in front.
- **Why didn't my shortcut run?** The Trigger Inspector in Activity explains,
  step by step, what KeyFlow would do with a shortcut.

## Changes worth knowing

- The configuration moves to schema 26. KeyFlow 0.4.0 and earlier can't read
  it; a pre-migration backup is kept automatically.
- Shortcuts on the same keys are a conflict only when the apps they work in
  overlap.

## Installation and updates

KeyFlow 0.2.0 and later offer this version through the in-app updater. New
installs can download the disk image from the GitHub release.

## Known limitations

See [Implementation status](IMPLEMENTATION_STATUS.md).
