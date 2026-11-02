# ADR 0004: Require requalification after recognizer and calibration algorithm changes

- Status: Accepted
- Date: 2026-11-03
- Owners: KeyFlow maintainers
- Related issue or pull request: Gesture Calibration feature branch

## Context

Saved custom gestures and calibration profiles were derived and checked by a
specific version of KeyFlow's recognition code. Before 0.2.0 was published,
several recognizer behaviors changed in ways that alter what a saved gesture
matches:

- features stay continuous across a staggered lift instead of treating a lift
  as motion;
- shape distance is measured relative to the template's own size;
- sequential lifts must be separated in time;
- compound stages rebase at the turn point between stages, and a stage after
  a hold, zone, or physical click, or after a pause following a swipe, starts
  timing when the hand leaves the rest (bounded by the previous stage's
  maximum duration);
- geometry, direction, and contact movement are measured in the trackpad's
  physical proportions;
- intent inference uses only frames with every finger down.

Calibration analysis also changed: activation is now derived from resting
versus intentional travel and per-contact noise, field groups are gated by
replay, and the profile records the macOS build number (`ProductBuildVersion`)
instead of a human-readable version string.

A gesture qualified, or a calibration derived, by the earlier code could
therefore behave differently from what the user tested. Silently running it
would break the qualification promise in
[ADR 0001](0001-positive-only-gesture-teaching.md).

## Decision

- **Custom gestures:** `CustomGestureQualification.currentAlgorithmVersion` is
  2. The compiler runs only definitions whose qualification is `qualified` with
  the current algorithm version. Older qualifications compile to nothing and
  the Library shows them as **Needs Retest**.
- **Recognition edits:** changing how a saved gesture recognizes contacts
  (finger count, coexistence, stages, or activation) saves it with the new
  qualification state `needsRetest`, which also compiles to nothing. Name,
  action, enablement, and ordering changes keep the qualification.
- **Requalification:** Test Lab can requalify a gesture that needs a retest.
  It writes a new qualification with the current algorithm version after an
  unbroken run of passing attempts: three intended attempts for a single-stage
  gesture; five intended and three not-intended attempts for a sequence. It
  never changes how the gesture recognizes contacts.
- **Calibration:** `GestureCalibrationProfile` profile and algorithm versions
  are 2. A stored profile with another version fails validation, so production
  thresholds apply. The stored profile is kept verbatim as an unavailable item
  ([ADR 0003](0003-gesture-configuration-schemas-21-24.md)) until a new
  calibration replaces it or the user removes it.

No configuration schema change is needed: the algorithm and profile versions
are already stored fields, and `needsRetest` is a new value of the stored
qualification state.

## Alternatives considered

- **Migrate old qualifications automatically.** Rejected: KeyFlow keeps no
  teaching examples, so it cannot prove an old gesture still matches what the
  user intended.
- **Keep old gestures running with a warning.** Rejected: they could fire the
  wrong action or miss intended input without the user noticing.
- **Delete affected gestures or profiles.** Rejected: it loses user data and
  prevents a downgrade within 0.2.x from using them.

## Consequences

- After upgrading to a 0.2.0 build, gestures created by earlier 0.2.0
  development builds stop running until they pass Test Lab once; calibration
  from those builds returns to production defaults until calibration runs
  again.
- Gesture settings keep showing the calibration status, so the user can see
  that a recalibration is needed.
- The next behavior change to recognition or calibration analysis must bump
  the matching version and follow this decision.

## Validation and rollback

Core tests cover the compiler's version gate, the Needs Retest state on
recognition edits, and calibration profile version validation; app tests cover
Library editing and Test Lab requalification. Rolling back to algorithm version 1 would require the same
requalification in the other direction; a version is never reused.
