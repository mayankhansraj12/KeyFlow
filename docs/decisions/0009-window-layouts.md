# ADR 0009: Move the focused window with layout actions

- Status: Accepted
- Date: 2026-12-11
- Owners: KeyFlow maintainers
- Related issue or pull request: Context and windows for 0.5.0

## Context

Window snapping was the most requested addition. KeyFlow already holds
Accessibility access, which is what moving another app's window needs.

## Decision

- A new action kind, `windowLayout`, stores a `WindowLayout` raw value: halves,
  quarters, thirds, two thirds, maximize, center, restore, and next or
  previous display. Window settings (a gap of 0 to 32 points and what
  repeating a half does) live in `ApplicationPreferences.windowManagement`.
  Both arrive with schema 26.
- `WindowLayoutCalculator` in KeyFlowCore is pure geometry in top-left-origin
  points: whole-point frames, equal gaps between windows and at the edges,
  size cycling (one half, two thirds, one third) for a half repeated within
  two seconds on the same window, and proportional display moves.
- `WindowLayoutPerformer` reads screens on the main actor and runs every
  Accessibility call on a private serial queue with the existing 0.25-second
  messaging timeout. It refuses full-screen and fixed-size windows, sets size,
  position, then size again, turns `AXEnhancedUserInterface` off for the move
  and always restores it, and moves a window that refused to shrink back
  inside the screen. The frames before a move are kept in a 64-entry
  in-memory cache for Restore.
- A Window Layouts page offers a tile per layout with a shortcut recorder, and
  adds eleven recommended Control-Option shortcuts only where the keys are
  free.

## Alternatives considered

- **Private window-server calls.** Rejected: Accessibility is documented and
  already granted.
- **Snapping by dragging.** Deferred: it needs a mouse event tap.

## Consequences

- No new permission. KeyFlow reads and changes only the focused window's
  position and size, never titles or contents, and never stores frames.
- The event tap path is unchanged: a layout shortcut is an ordinary rule.
- Full-screen windows and moving between Spaces aren't supported.

## Validation and rollback

- Calculator tests cover every layout on four screen shapes with and without
  gaps, cycling, centering, display moves, and screen selection. Performer
  tests use a fake accessor for refusals, re-anchoring, restore, and the cache
  limit.
- Physical checks: notched and external displays, displays above and to the
  left, Stage Manager, and apps with minimum sizes.
