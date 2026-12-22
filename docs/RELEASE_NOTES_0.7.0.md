# KeyFlow 0.7.0 — Unreleased draft

> [!WARNING]
> This is a draft for a version that has not been published. The latest
> published release is [KeyFlow 0.6.0](RELEASE_NOTES_0.6.0.md).

## Highlights

- **A beta channel.** Choose **Beta** under Updates to try new features before
  everyone else. You still get every stable release, and switching back to
  Stable never installs an older version.

- **Hyper Key (beta).** Turn Caps Lock into ✦, a modifier no app uses, so
  your shortcuts never clash with an app's. A quick tap sends Escape.

- **What's New.** After an update, Overview and the menu-bar menu offer these
  notes until you open or dismiss them. Find them again under About.

- **Modifier taps.** Tap or double-tap a ⌘, ⌥, ⌃, or ⇧ key on its own to run a
  shortcut. The left and right keys are separate, and the key still works
  normally with other keys.

- **Repeat while held.** A shortcut that presses keys can keep pressing them
  while you hold it, at your Mac's key repeat speed.

- **Find and arrange your shortcuts.** Search the Shortcuts page by action,
  app, keys, or status, duplicate a shortcut as a starting point for the next
  one, and drag shortcuts into the order you like.

- **Key names that match your keyboard.** Shortcuts show the characters of your
  keyboard layout, for example on French or German keyboards. The physical key
  that runs a shortcut stays the same.

## Changes worth knowing

- The configuration moves to schema 29. KeyFlow 0.6.0 and earlier, and the first
  0.7.0 beta, can't read it; a pre-migration backup is kept automatically.
- Hyper Key is off by default. It's the first feature that changes how a key
  reaches every app, so it arrives on the beta channel first.
- One modifier key can have a tap or a double tap, not both in the same app.
  Taps don't work while Secure Input is on, for example in a password field.
- KeyFlow sees modifier keys being pressed only while a modifier-tap shortcut
  is on.

## Installation and updates

KeyFlow 0.2.0 and later offer this version through the in-app updater once it
is published.

## Known limitations

See [Implementation status](IMPLEMENTATION_STATUS.md).
