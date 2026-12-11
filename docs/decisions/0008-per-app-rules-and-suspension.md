# ADR 0008: Limit shortcuts to apps and pause KeyFlow in chosen apps

- Status: Accepted
- Date: 2026-12-11
- Owners: KeyFlow maintainers
- Related issue or pull request: Context and windows for 0.5.0

## Context

Every shortcut applied in every app. Users wanted the same keys to do
different things in different apps, and games, virtual machines, and remote
desktops need raw keys and gestures with KeyFlow out of the way.

## Decision

- A shortcut can carry an optional `ApplicationCondition`: **only in** or
  **all apps except** a list of up to 32 bundle identifiers, compared without
  regard to case. Absent means every app, so existing rules are unchanged.
- `ApplicationPreferences.suspendedApplications` lists up to 64 apps where
  KeyFlow pauses itself.
- Both arrive with configuration schema 26, together with the window layout
  action (ADR 0009). Absent fields decode as everywhere and nothing suspended.
- Each runtime snapshot compiles identifiers into an `ApplicationContextTable`
  of small integers. The trigger index keeps up to eight rules per chord and
  picks, in order: the first only-in rule for the frontmost app, the first
  all-except rule that doesn't exclude it, then the first plain rule. The tap
  reads two integers; it never sees a string.
- `FrontmostApplicationMonitor` follows `NSWorkspace` activation
  notifications, which need no permission. A frontmost change aborts pending
  recognition but keeps the swallowed-key ledger, so a consumed key's release
  is still swallowed. Entering a suspended app uses the full reset; while
  suspended, keyboard and gesture handling behave exactly as paused.
- Rules on the same keys conflict only when the apps they apply in overlap; an
  only-in rule overrides a plain or all-except rule instead.
- The Trigger Inspector in Activity explains, step by step, whether a pressed
  chord would run in the last app used, from a pure `TriggerExplainer`.

## Alternatives considered

- **Matching on bundle identifier strings in the tap.** Rejected: string work
  on the thread every key press waits for.
- **Per-window or per-URL conditions.** Deferred: they need Accessibility
  reads on every focus change.

## Consequences

- No permission. The frontmost bundle identifier lives in memory only and is
  never logged.
- Non-activating panels (Spotlight, launchers) don't change the frontmost app,
  and a chord pressed within one run-loop hop of an app switch uses the
  previous app's rules.

## Validation and rollback

- Core tests cover case-insensitive matching, every domain-overlap pair,
  precedence including unknown apps, the context table, validation, and the
  schema 25 migration. App tests hold a consumed chord across a switch into a
  suspended app and check the monitor and runtime.
- Rollback requires a schema 27 that drops conditions; older builds refuse
  schema 26 files.
