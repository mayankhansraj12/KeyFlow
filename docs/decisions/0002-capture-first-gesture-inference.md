# ADR 0002: Infer custom gestures from the first recording

- Status: Accepted
- Date: 2026-07-20 (amended 2026-11-03: full-contact measurement, lift timing)
- Owners: KeyFlow maintainers
- Related issue or pull request: Gesture Calibration feature branch

## Context

The first Gesture Studio implementation exposed runtime primitive names as a
pattern selector. Users had to choose Move Left, Move Right, Pinch, Rotate, or
another internal family before recording. That made custom creation feel like a
preset editor and prevented the touch response from defining the gesture.

## Decision

Custom creation is capture-first:

- setup asks only for a name, finger count, and coexistence policy;
- the first technically complete recording is analyzed after full release;
- a deterministic bounded classifier inspects click state and lift timing (a
  sequential lift needs one lift per frame, at least 100 ms apart), and
  measures centroid path, translation direction, scale, rotation, and
  stationary time only from frames in which every finger is down, so a
  staggered lift never reads as movement;
- the learned result is shown in the creator with measured evidence;
- repeated examples must match that inferred intent before they count; and
- derivation, persistence, compilation, and runtime matching continue to use
  the existing validated primitive and normalized-shape formats.

Non-linear centroid trajectories become custom path templates. Straight and
diagonal movement, spacing changes, rotation, tap, hold, physical click, and
sequential lift use specialized bounded recognizers. Simultaneous arbitrary
multi-channel programs remain outside this change; ordered combinations belong
to Create Sequence.

## Consequences

The preset catalog and selector are removed. No persisted schema migration is
required, and existing saved gestures remain compatible. Inference runs once
per first completed teaching example outside the native callback. It performs
linear work over at most 480 bounded samples and stores no additional raw data.

## Validation and rollback

Focused deterministic tests cover every inferred family, contradictory repeat
rejection, recording lifecycle, creator rendering, qualification, and save
cleanup. Rolling back the creator can restore an explicit intent selection
without changing saved definitions or the runtime snapshot format.
