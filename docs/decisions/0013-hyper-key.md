# ADR 0013: Make Caps Lock a Hyper modifier through a HID key mapping

- Status: Accepted
- Date: 2026-12-21
- Owners: KeyFlow maintainers
- Related issue or pull request: Hyper Key beta for 0.7.0

## Context

Shortcuts that use ⌘, ⌥, or ⌃ often clash with apps. A modifier no app uses
gives users a conflict-free layer, and Caps Lock is the usual choice. This is
the first KeyFlow feature that changes how a key reaches every app, so it ships
through the beta channel (ADR 0012) first.

## Decision

- **Mapping.** While Hyper Key is on and KeyFlow isn't paused, KeyFlow sets
  the HID `UserKeyMapping` property (Caps Lock, usage 0x700000039, to F18,
  0x70000006D) through the public `IOHIDEventSystemClient` API that `hidutil`
  uses. It needs no permission and lasts until logout. KeyFlow merges its
  entry with existing mappings, refuses to turn on when another mapping
  already involves either key, and removes only its own entry when Hyper Key
  is turned off, KeyFlow pauses (including the emergency pause), or it quits.
  A user-defaults flag lets the next launch remove a mapping left by a crash.
- **Modifier.** `ModifierKeys.hyper` (bit 5) is a shortcut modifier like ⌘, ⌥,
  and ⌃, shown as ✦. Schema 28 clears that bit from stored shortcuts, though
  no earlier build set it.
- **Engine.** F18 key events drive a timer-free Hyper state in the Core
  trigger engine. A key pressed while Hyper is held matches with ✦ and is
  always swallowed, even without a shortcut, so Caps Lock combinations never
  type into apps. A press of at most 250 ms with no other key is a tap, which
  sends a marker-tagged Escape when enabled. Before acting on a held Hyper,
  the tap checks that F18 or Caps Lock is physically down, so a missed release
  can never leave every key swallowed.
- **Recording.** The shortcut recorder treats F18 as ✦ while recording.

## Alternatives considered

- **A virtual HID driver (Karabiner-style).** Rejected: it needs a system
  extension and user approval, which is far more invasive.
- **Emitting ⌃⌥⇧⌘ as Hyper.** Rejected: apps and macOS already use that
  combination (⌃⌥⇧⌘. starts a sysdiagnose).
- **Modifier taps and repeat-while-held now.** Deferred to a later beta; they
  need `flagsChanged` observation.

## Consequences

- No new permission. Caps Lock no longer toggles letter case while Hyper Key
  is on, and an F18-only shortcut can't fire.
- After a crash, Caps Lock acts as F18 until KeyFlow relaunches or the user
  logs out; `hidutil property --set '{"UserKeyMapping":[]}'` is the last
  resort and clears every such mapping.

## Validation and rollback

- Core tests cover taps at 250 and 251 ms, chords, unassigned keys, repeats,
  reset, pause, the release check, and the schema 27 migration. App tests drive
  the remapper with a fake applier (merge, refusal, removal of only its entry,
  crash reconciliation, pause tracking) and the tap with injected key state.
- The mapping was applied, read back, and cleared on a development Mac with no
  permission prompt.
- Hardware matrix before stable: built-in, Magic Keyboard (wired and after
  wake), ISO and JIS layouts, Karabiner-Elements installed, VoiceOver, and
  `kill -9` while Caps Lock is held.
