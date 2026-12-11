# ADR 0006: Add the action library through a Core catalog and configuration schema 25

- Status: Accepted
- Date: 2026-12-11
- Owners: KeyFlow maintainers
- Related issue or pull request: Action library for 0.4.0

## Context

Until 0.4.0 a keyboard shortcut could only open an application, and custom
gestures offered a short fixed list. Several exhaustive switches decided which
actions were allowed where. Adding actions one at a time would have meant
editing each switch and each picker, and older builds would misread a stored
action kind they didn't know.

## Decision

- `Mapping` stays the stored rule. New capability arrives as new `ActionKind`
  cases and one optional field, `ActionDefinition.keyStroke`, written only when
  present, so existing rules encode byte for byte as before.
- New kinds: `sendKeystroke`, `openLink`, `openFile`, `mediaControl`,
  `systemControl`, and `runShortcut`. Typed arguments are stored as the raw
  value of a Core enum (`MediaCommand`, `SystemCommand`) in `value`.
- `ActionCatalog` in KeyFlowCore describes every kind once: category, symbol,
  argument kind, and the trigger families allowed (keyboard, run-once gesture,
  continuous gesture, window-switcher gesture). Validation, gesture coding,
  and the shared action editor read it. The retired `openURL` and `typeText`
  kinds stay decodable but belong to no family, so they never run.
- The configuration moves to schema 25. Every new field decodes optionally, so
  the migration rewrites nothing; an older build refuses the file instead of
  misreading it.
- Performers sit behind protocols (`KeystrokePosting`, `ResourceOpening`,
  `ShortcutsRunning`, `SystemCommandPerforming`, `MicrophoneMuteControlling`,
  `KeepAwakeControlling`) so execution is tested with fakes. Child processes
  run through a cancellable `ProcessRunner` with a timeout and no captured
  output unless listing shortcuts.

## Alternatives considered

- **A new rule model.** Rejected: it would require a large migration and
  rewrite stored files for no user benefit.
- **Tolerant per-rule decoding now.** Deferred: the schema bump already stops
  older builds from misreading new kinds, and preserving unreadable rules needs
  model storage that the frozen `AppModel` cannot take yet.
- **Symbolic hot keys for Show Desktop.** Rejected in favour of Mission
  Control's documented launch argument, which doesn't depend on the user's
  keyboard shortcut settings.

## Consequences

- No new permission or entitlement. Press Keys posts marker-tagged events with
  exactly the stored modifiers, so KeyFlow never re-triggers on its own output.
- Opening an app, file, link, or shortcut ignores a repeat while the first is
  still running; Press Keys and media keys run on every trigger.
- Logs record only the action kind and an error category.

## Validation and rollback

- Core tests pin the family matrix, argument validation, byte-identical
  encoding without a keystroke, keystroke round trips, and schema 24 to 25
  migration. App tests route each kind to a fake performer, run the process
  runner against real `echo` and `sleep`, and render every argument control.
- Physical checks: Press Keys into TextEdit and Terminal while the trigger's
  modifiers are held; each system command on macOS 15 and later; Run Shortcut
  with a deleted, a slow, and an input-asking shortcut.
- Rollback requires a schema 26 that maps new kinds back to disabled rules;
  older builds keep refusing schema 25 files, as designed.
