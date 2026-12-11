# KeyFlow 0.4.0

Released 2026-12-11. KeyFlow 0.4.0 adds the action library, an emergency pause,
safe start, and Backups and Transfer. The previous release is
[KeyFlow 0.3.0](RELEASE_NOTES_0.3.0.md).

## Highlights

- **An action library.** A keyboard shortcut or custom gesture can now do much
  more than open an app: press other keys, open a link, file, or folder,
  control media and brightness, lock the screen, sleep the display, show
  Mission Control or the desktop, mute the microphone, keep the Mac awake, or
  run a shortcut from the Shortcuts app.
- **Backups and Transfer.** Export your settings to a file, bring them to
  another Mac with a preview of every change, and restore an earlier backup in
  two clicks.
- **An emergency pause.** Press Escape five times quickly to pause every
  shortcut and gesture. If KeyFlow ever fails to start twice in a row, it
  starts paused so you stay in control.

## Changes worth knowing

- The configuration moves to schema 25. KeyFlow 0.3.0 and earlier can't read
  it; a pre-migration backup is kept automatically.
- Imported shortcuts and custom gestures are added turned off, and imported
  custom gestures need a Test Lab pass on the new Mac.

## Installation and updates

KeyFlow 0.2.0 and later offer this version through the in-app updater. New
installs can download the disk image from the GitHub release.

## Known limitations

See [Implementation status](IMPLEMENTATION_STATUS.md).
