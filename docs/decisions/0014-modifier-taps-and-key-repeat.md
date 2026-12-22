# ADR 0014: Run shortcuts from modifier taps and repeat held Press Keys shortcuts

- Status: Accepted
- Date: 2026-12-22
- Owners: KeyFlow maintainers
- Related issue or pull request: Modifier taps and key repeat for 0.7.0

## Context

ADR 0013 deferred two requests: running a shortcut by tapping a modifier on its
own, and Press Keys shortcuts that keep pressing while held. Taps need
`flagsChanged` events, which KeyFlow has never observed, and a modifier tap is
easy to mistake for ordinary typing.

## Decision

- **Trigger.** Schema 29 adds the `modifierTap` trigger kind with a tap count of
  one or two. It names one of the eight left or right ⌘, ⌥, ⌃, and ⇧ keys; fn
  and Caps Lock are left out. A tap and a double tap of the same key conflict
  where their apps overlap, so a single tap never waits for a second one and
  no timer is needed.
- **Recognition.** A fixed-size Core detector uses event timestamps only. A
  press with no other modifier or ✦ held, released within 250 ms, is a tap; a
  second press within 300 ms of the release continues a double tap. Any key,
  click, trackpad gesture, or other modifier in between cancels it. Presses
  are read from the per-key device bits, so software that only changes the
  shared modifier flags can't start a tap.
- **Observation.** `flagsChanged` is in the event tap's mask only while a usable
  modifier-tap shortcut is on. A tap's mask is fixed at creation, so the tap
  thread installs a new tap, then removes the old one; if macOS refuses the new
  tap, the old one stays and the 15-second health check asks again. The status
  doesn't change and swallowed keys stay known. Modifier events always pass
  through unmodified.
- **Veto.** Just before a tap fires, KeyFlow asks whether Secure Input is on,
  because macOS then hides key presses and ⇧ with a letter looks like a tap of
  ⇧. It also asks how long ago the hardware last produced a key press, click,
  drag, or scroll; anything since the first press cancels the tap. These
  questions go to macOS from the action queue, never from the tap callback.
- **Repeat while held.** An optional setting on reserved Press Keys shortcuts.
  The first press runs as before. Each autorepeat macOS sends for the same
  keys presses the recorded keys again, straight from the engine's queue and
  without an Activity entry. Releasing the key, changing modifiers, another
  shortcut, an app switch, or a new configuration ends it.

## Alternatives considered

- **Always observing modifier changes.** Rejected: most users have no tap
  shortcut, and KeyFlow should see no more input than it uses.
- **Restarting the tap to change its mask.** Rejected: it would drop the
  swallowed keys and flash a stopped status.
- **Allowing a tap and a double tap on one key.** Rejected: every single tap
  would have to wait 300 ms.
- **A repeat timer of KeyFlow's own.** Rejected: a missed release could leave it
  running, and it would ignore the user's key repeat settings.

## Consequences

- No new permission. Only the latest modifier press is kept, in memory, and it
  is never stored or logged.
- Taps don't work while Secure Input is on. With Sticky Keys, a tap both latches
  the modifier and runs the shortcut.
- Media keys such as volume aren't visible as key presses, so pressing one with
  a modifier for under 250 ms can count as a tap of that modifier.
- With key repeat turned off in System Settings, held shortcuts don't repeat.
- Older builds refuse schema 29 files.

## Validation and rollback

- Core tests script timestamped events: 250 and 251 ms, 300 and 301 ms, every
  interruption, both sides, triple taps, app precedence, conflicts, pause,
  reset, repeats, and the schema 28 migration. App tests feed real `CGEvent`
  values to the tap handler with a scripted veto, and drive the tap thread with
  stand-in taps through swaps, refusals, and concurrent starts and stops.
- Hardware matrix before stable: device bits on built-in, Magic, and
  third-party keyboards; ⇧ with letters in a password field; ⇧-scroll and
  ⌥-drag; a tap shortcut turned on and off while typing; Karabiner-Elements;
  Sticky Keys; and held repeats in several apps.
- Turning off every modifier-tap shortcut returns the event tap to its earlier
  mask. Rolling back the format needs a schema 30 that drops the new fields.
