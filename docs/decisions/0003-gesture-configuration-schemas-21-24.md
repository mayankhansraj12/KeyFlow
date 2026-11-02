# ADR 0003: Persist calibration and custom gestures in configuration schemas 21–24

- Status: Accepted
- Date: 2026-11-03 (records decisions made while schemas 21–24 were developed; amended the same day for verbatim preservation of unusable items)
- Owners: KeyFlow maintainers
- Related issue or pull request: Gesture Calibration feature branch

## Context

The published KeyFlow 0.1.7 stores configuration schema 20. Trackpad
calibration and Gesture Studio (unreleased, KeyFlow 0.2.0) need to persist new
state: derived recognition thresholds and saved custom gestures. Every
persisted-schema change requires a decision record (see the
[ADR index](README.md)); schemas 21–24 were introduced without one. This
record documents them together.

Constraints:

- configuration is local JSON, written atomically with rolling backups;
- raw trackpad frames, coordinates, and teaching examples must never be
  persisted (see [Privacy](../PRIVACY.md));
- an existing installation must behave exactly as before until the user
  explicitly calibrates or creates a gesture;
- one invalid or unknown gesture must not make the whole configuration
  unreadable.

## Decision

Each schema step is a one-version migration in `ConfigurationMigrator`:

| Schema | Adds | Migration from the previous schema |
|---|---|---|
| 21 | Optional `gestureSettings.calibrationProfile`: derived thresholds, profile and algorithm versions, aggregate quality, completed trial kinds, accepted-trial count, date, and macOS major version/build | Sets no profile, so production thresholds stay in effect until calibration is explicitly applied |
| 22 | `gestureSettings.customGestures`: bounded custom-gesture definitions (primitive, shape, or compound) with qualification state and coexistence policy | Sets an empty list, so no custom candidate is compiled until one is created, qualified, enabled, and assigned |
| 23 | Per-definition `verificationLevel` (`positiveExamplesOnly` or `safetyTested`) | No stored change. A schema 22 definition has no field and decodes as `safetyTested` when qualified, because it passed the former mandatory negative-control flow ([ADR 0001](0001-positive-only-gesture-teaching.md)) |
| 24 | An explicit per-shape minimum match requirement (stored range 1–100%; the 0.2.0 editor offers 50–99%), stored as the shape template's tolerance over a widened validated range | No stored change. Existing learned tolerances keep their values and meaning |

Decoding boundaries: stored content this build cannot use is never dropped.

- A calibration profile that fails validation (unsupported profile or algorithm
  version, invalid trial count, OS metadata, or date) is not applied; the
  production thresholds apply. Its stored JSON is kept and written back
  verbatim on every save until a new calibration replaces it or the user
  removes the calibration.
- Each custom gesture decodes independently. A definition that cannot be
  decoded at all (for example one written by a newer build) is kept as raw
  JSON and re-emitted verbatim after the decodable definitions. A definition
  that decodes only partially, such as one with an unsupported kind or action,
  stays in the Library as unsupported and inactive, and its original JSON is
  re-emitted until the user edits it. A definition that decodes but fails the
  current validator stays visible in the Library so it can be deleted.
- Every such item is counted as an unavailable stored item: the app shows a
  notice after loading, and the diagnostics export reports the count.
- Only derived parameters are stored: thresholds, primitive parameters, and for
  shapes a normalized 32-point centroid template with its size/rotation
  choices and tolerance.

## Alternatives considered

- **A separate calibration or gesture file.** Rejected: it would need its own
  atomic-write, backup, revision, and recovery path, and could drift from the
  mappings that reference custom gestures.
- **One combined schema bump.** Rejected while the features were developed
  incrementally; each step stays a small, testable migration.
- **Storing teaching examples for later re-derivation.** Rejected for privacy
  and size; re-teaching asks for new examples instead.

## Consequences

- **Downgrade:** a build that understands only schema 20 (KeyFlow 0.1.7)
  rejects a schema 21+ file as unsupported. Downgrading is not supported
  ([Update policy](../UPDATE_POLICY.md)); the pre-migration copies kept in
  `Backups` are the recovery path.
- **Forward compatibility:** because unusable items are preserved verbatim, a
  file opened by an older 0.2.x build keeps gestures and calibration saved by a
  newer one.
- **Runtime:** a missing profile or empty gesture list compiles to exactly the
  0.1.7 behavior. Applying calibration or saving a gesture publishes a new
  immutable runtime snapshot only after an atomic save.
- **Privacy:** persisted data is limited to the derived values above.
- **Compatibility:** schema 24's wider tolerance range is accepted only by
  builds with schema 24 validation.

## Validation and rollback

Core tests cover each migration step from schema 20 to 24, the schema 22
verification fallback, calibration-profile validation, custom-gesture
persistence, and verbatim round-tripping of undecodable and unsupported items;
app tests cover calibration and Library persistence.
Configuration schema changes stay serialized: the next change takes schema 25
with its own record.
Rolling back a feature keeps decoding its schema fields and ignores them
rather than lowering the schema number.
