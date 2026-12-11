# ADR 0010: Run named action sequences and insert text

- Status: Accepted
- Date: 2026-12-11
- Owners: KeyFlow maintainers
- Related issue or pull request: Automations for 0.6.0

## Context

Every shortcut and gesture ran exactly one action. Users wanted small
routines ("mute, open Zoom, move it left") and boilerplate text, without
rewriting each trigger's stored format.

## Decision

- **Sequences are named library objects.** `ActionSequence` holds a name, 1 to
  16 steps (each an action and a wait of up to 10 seconds, at most 30 seconds
  in total), what to do when triggered while running (ignore, or start over),
  and whether links may run it. A new `runSequence` action refers to one by
  identifier, so every trigger family gains multi-step behaviour with no
  change to its own stored shape. A deleted sequence shows as missing and does
  nothing.
- **No nesting.** Steps come from a `sequenceStep` family that excludes
  `runSequence`, the window switcher, and continuous volume.
- **Running.** `SequenceRunner` runs at most four sequences at once, each for
  at most a minute. The first failing step stops the run and Activity records
  "Stopped at step N of M" without the action's value. Pausing KeyFlow, an
  emergency pause, and quitting stop every run.
- **Insert Text** (`insertText`, 1 to 2,000 characters) types through
  marker-tagged Unicode key events from a private event source, in chunks of
  at most 20 UTF-16 units that never split a character, 8 ms apart. It never
  uses the clipboard and stops if Secure Input turns on.
- Sequences and the link switch live in `ApplicationPreferences.automation`,
  added with schema 27.

## Alternatives considered

- **Steps stored inside each mapping.** Rejected: every trigger family would
  need its own stored shape, and gestures couldn't share a routine.
- **Pasting through the clipboard.** Rejected: it overwrites the user's
  clipboard and exposes the text to clipboard managers.

## Consequences

- No new permission. Typed text never appears in logs or Activity.
- Text and keystroke steps are marked in the editor when a sequence can be run
  by links (ADR 0011).

## Validation and rollback

- Core tests cover validation bounds, the non-nesting family, and grapheme-safe
  chunking with emoji and combining marks. App tests drive the runner with a
  controllable sleeper (order, failure, ignore and restart, the four-run cap,
  cancellation) and route Insert Text and Run Sequence through the executor.
- Physical checks: Insert Text into TextEdit, Terminal, and a password field;
  Escape five times, sleep, and quit while a sequence runs.
