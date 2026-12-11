# ADR 0011: Accept opt-in keyflow:// links for sequences, pause, and resume

- Status: Accepted
- Date: 2026-12-11
- Owners: KeyFlow maintainers
- Related issue or pull request: Automations for 0.6.0

## Context

Stream Deck, Shortcuts, Raycast, and shell scripts can open URLs. A URL scheme
lets them drive KeyFlow without a plug-in, but any local process (and any web
page, after the browser asks) can open a URL, so the sender is never trusted.

## Decision

- KeyFlow registers the `keyflow` scheme. Exactly three forms are accepted,
  with no query, fragment, user, or port: `keyflow://run/<sequence id>`,
  `keyflow://pause`, and `keyflow://resume`.
- **Off by default.** Links do nothing until **Allow keyflow:// links** is on,
  and `run` runs only sequences marked **Allow links**.
- A link carries no data: the sender chooses which allowed sequence runs but
  can't supply text, a link, or keys, so KeyFlow's Accessibility access can't
  be borrowed for arbitrary input.
- At most five links are accepted per rolling second. `resume` lifts only a
  pause a `keyflow://pause` link set, never a pause the user or the emergency
  pause set. Runs are recorded in Activity as "Triggered externally".

## Alternatives considered

- **Links with parameters.** Rejected: they would let any process type text or
  open links through KeyFlow.
- **An App Intents surface.** Deferred until SwiftPM can extract its metadata.

## Consequences

- `Info.plist` gains `CFBundleURLTypes`; `Scripts/verify-app.sh` checks it.
- KeyFlow doesn't record which app opened a link.
- Imports never grant link access: replacing General Preferences keeps this
  Mac's link switch, and every imported sequence arrives with links off.

## Validation and rollback

- Core tests accept the three forms and reject every other shape, and check
  the rate limiter. App tests check the off switch, the allow list, paused
  state, and that `resume` lifts only a link's pause.
- Rollback: turning the switch off disables links entirely.
