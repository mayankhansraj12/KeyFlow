# KeyFlow 0.3.0 — Unreleased draft

> [!WARNING]
> This is a draft for a version that has not been published. The latest
> published release is [KeyFlow 0.2.0](RELEASE_NOTES_0.2.0.md).

## Highlights

- **A redesigned interface.** The main window moves to a sidebar with an
  Overview page that shows at a glance whether KeyFlow is working, and every
  settings page shares one consistent, easier-to-scan layout.
- **A friendlier first run.** A short welcome guide walks through the
  permissions KeyFlow needs and the features worth turning on first.
- **A clearer menu-bar menu.** A plain-language status line, Pause and Resume,
  and direct links to each section. The menu-bar icon shows when KeyFlow is
  paused.
- **Gesture Studio, reorganized.** Studio opens on My Gestures. The Library
  has toolbar actions, status badges, and a switch to turn each gesture on or
  off; the creator shows its progress as Set Up, Teach, Check, and Save, with
  technical details tucked away; Test Lab can switch gestures from its header.
- **Calmer windows.** Trackpad Calibration, Software Update, and alerts share
  the same layout, with readable release notes and labelled progress.

- **Secure Input, explained.** When a password field or Terminal's Secure
  Keyboard Entry hides key presses, Overview says so instead of leaving
  shortcuts silently unresponsive, and no half-pressed shortcut stays stuck.
- **A faster, measured keyboard path.** Shortcuts are looked up through a
  prebuilt index, with performance budgets enforced by tests.

## Changes worth knowing

- The Sound Bar and Gesture Studio settings now open as pages in the main
  window instead of separate windows.
- Restore Defaults for the window switcher moved to the page toolbar and asks
  for confirmation.
- In Gesture Studio, saving now reads **Save Turned Off** and **Save and Turn
  On**, and a test of the gesture itself is **Test the Gesture**.

## Installation and updates

KeyFlow 0.2.0 offers this version through its in-app updater once it is
published.

## Known limitations

See [Implementation status](IMPLEMENTATION_STATUS.md).
