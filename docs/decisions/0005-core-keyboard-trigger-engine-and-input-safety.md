# ADR 0005: Match keyboard shortcuts in a Core trigger engine with one reset path and Secure Input awareness

- Status: Accepted
- Date: 2026-12-11
- Owners: KeyFlow maintainers
- Related issue or pull request: Input foundations for 0.3.0

## Context

The keyboard event tap matched shortcuts with a linear scan over every
keyboard rule and kept the set of swallowed keys inside `KeyboardEngine`,
which can only be tested with real `CGEvent`s. Upcoming features (modifier
taps, leader keys, an emergency pause) add state to the same callback, and
every system-wide key press waits for it. Three further gaps existed:

- A mouse-up that KeyFlow posted itself while handing back a click was checked
  for pairing before its synthetic marker, so it could take the pairing of a
  real click.
- While another app holds macOS Secure Input, the session tap receives no key
  events. A chord swallowed just before Secure Input turned on could keep its
  key marked as swallowed, and nothing told the user why shortcuts stopped.
- No test measured the cost of the key path.

## Decision

- Keyboard matching moves into KeyFlowCore. `KeyboardTriggerIndex` is built
  once per `RuntimeSnapshot` and maps key code plus supported modifier bits to
  the first matching rule, so a key press costs one dictionary lookup.
  `KeyboardTriggerEngine` is a value type that takes a `KeyInputEvent` and
  returns a fixed-size `KeyInputDecision`; it owns the swallowed-key ledger.
  `KeyboardEngine` normalizes the `CGEvent`, calls the engine once under its
  existing lock, and applies the decision. Rule actions still run on the
  dispatch queue, never on the tap thread.
- There are two reset levels. `abortPendingRecognition()` forgets partial
  recognition but keeps the ledger, so a swallowed key's release is still
  swallowed. `resetTransientState()` forgets everything and is the only path
  used when the tap is disabled, KeyFlow pauses or stops, or Secure Input
  turns on. After it, nothing is swallowed until a new press matches.
- Every event carrying KeyFlow's synthetic marker passes before any pairing or
  matching.
- An Escape counter (five plain Escapes within two seconds) is built into the
  engine but stays off until a later release adds its setting.
- `SecureInputMonitor` asks macOS once per second whether Secure Input is on,
  shows the answer on Overview and in General, and performs the full reset on
  each rising edge. It learns only yes or no.
- Two `performanceBudget` tests guard the key path: 100,000 mixed events
  through the Core engine and 10,000 real key events through the tap handler,
  each in under 200 ms.

## Alternatives considered

- **Keep the linear scan.** Simple, but its cost grows with every rule and every
  future trigger family, on a thread every key press waits for.
- **Observe Secure Input with notifications.** macOS offers no public
  notification for it; polling a single boolean once per second is cheap.
- **Swallow keys conservatively after a reset.** Rejected: a key stuck as
  swallowed is worse for users than an orphan release reaching an app.

## Consequences

- Matching behaviour is unchanged: first rule wins, repeats never fire again,
  and a consumed chord's repeats and release are swallowed.
- No persisted data, permission, or network change. Secure Input polling adds
  one wake-up per second with half a second of tolerance.
- Logs record only "Secure Input on" or "off"; the holding process is never
  queried.

## Validation and rollback

- Core tests pin the index against a linear scan on seeded rule sets, the
  ledger lifecycle, both reset levels, and the dormant Escape counter.
- App tests cover the marker-first mouse-up, both tap-disabled variants, and
  the Secure Input monitor with a scripted probe.
- Physical checks: hold a consumed chord while turning on Terminal's Secure
  Keyboard Entry, and while focusing a Safari password field; nothing stays
  stuck and the Overview notice appears within about a second.
- Rollback is a revert: no stored format depends on this change.
