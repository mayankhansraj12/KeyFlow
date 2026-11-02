# ADR 0001: Use positive-only custom-gesture teaching

- Status: Accepted
- Date: 2026-07-19 (amended 2026-11-03: Test Lab requalification, buffer lifetime)
- Owners: KeyFlow maintainers
- Related issue or pull request: Gesture Calibration feature branch

## Context

Gesture Studio originally required three negative controls after positive
teaching, then changed those controls to an optional safety phase. Both designs
left a second recording concept in the ordinary creation flow. Users reasonably
interpreted that phase as more training, and imperfect counterexamples could
still make the workflow feel contradictory or broken.

Positive examples already express the intended gesture. Qualification can
deterministically replay those examples and check conflicts without asking the
user to teach what the gesture is not.

## Decision

Ordinary custom-gesture creation uses positive examples only:

- each complete capture must satisfy the selected intent before it counts;
- the accepted examples alone derive the immutable gesture definition;
- after derivation, KeyFlow immediately replays those examples and runs static
  conflict analysis;
- no negative, counterexample, or safety-check capture is shown in the creator;
- a passing draft proceeds directly to action assignment; and
- a failing draft returns actionable teaching or conflict guidance.

Trackpad Calibration retains separate labelled noise trials because those
trials measure device-level thresholds rather than teach a custom gesture.
Saved-gesture Test Lab remains a non-executing diagnostic surface and is not a
required creation phase. It never changes how a gesture recognizes contacts. It
writes a new qualification only for a saved gesture that needs a retest (its
recognition was edited, or it was qualified by an earlier recognizer
algorithm), and only after the required unbroken run of passing attempts
([ADR 0004](0004-recognizer-and-calibration-algorithm-version-2.md)).

## Compatibility

Schema 23 introduced the persisted verification-level field (see
[ADR 0003](0003-gesture-configuration-schemas-21-24.md)). Definitions saved
under schema 22 came from the former negative-control flow and decode as
safety tested; new creator definitions use positive-only verification. The
schema 22 → 23 migration changes no stored values, and no raw input is
persisted.

## Consequences

The creator has fewer states, less session-only storage, and no post-derivation
capture work. Runtime recognition and native callback behavior are unchanged.
Raw positive examples remain bounded in memory and are destroyed when the
Studio window closes; switching Studio tabs keeps an unsaved draft.

## Validation and rollback

Focused model tests cover immediate qualification, positive-intent rejection,
refinement, recording lifecycle, rendering, and save cleanup. Library tests
cover normal deletion and deletion of a legacy definition rejected by the
current validator. A rollback can restore a separate diagnostic workflow
without changing the persisted gesture definition format.
