# KeyFlow 0.6.0

Released 2026-12-11. KeyFlow 0.6.0 adds sequences, Insert Text, and opt-in
keyflow:// links. The previous release is
[KeyFlow 0.5.0](RELEASE_NOTES_0.5.0.md).

## Highlights

- **Sequences.** Build named routines of up to 16 actions, with waits between
  them, and run one from any shortcut or custom gesture.
- **Insert Text.** Type a saved phrase anywhere, without touching the
  clipboard.
- **Links from other apps.** Turn on keyflow:// links so Shortcuts, Stream
  Deck, and scripts can run the sequences you allow, or pause and resume
  KeyFlow. Links carry no text, links, or keys.

## Changes worth knowing

- The configuration moves to schema 27. KeyFlow 0.5.0 and earlier can't read
  it; a pre-migration backup is kept automatically.
- KeyFlow now registers the keyflow:// link type with macOS. Links do nothing
  until you turn them on.

## Installation and updates

KeyFlow 0.2.0 and later offer this version through the in-app updater. New
installs can download the disk image from the GitHub release.

## Known limitations

See [Implementation status](IMPLEMENTATION_STATUS.md).
