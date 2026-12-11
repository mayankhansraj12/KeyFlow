# ADR 0007: Export settings as keyflow-export-v1 and add a backup browser

- Status: Accepted
- Date: 2026-12-11
- Owners: KeyFlow maintainers
- Related issue or pull request: Backups and Transfer for 0.4.0

## Context

Users moving to a new Mac, or wanting to go back to earlier settings, had to
copy files out of Application Support by hand. KeyFlow already keeps rolling
backups and set-aside files but offered no way to see or use them.

## Decision

- **Export format.** `keyflow-export-v1` is a JSON envelope with the format
  marker, export date, app version, the exported sections, and a configuration
  in the stored format, including its own `schemaVersion`. Imports always run
  through `ConfigurationMigrator`, so the format survives later schema bumps.
- **What is never exported:** calibration, the custom screenshot folder,
  revisions, backups, and stored items this version can't use.
- **Import threat model.** An import file may come from anywhere. Before any
  decoding, files over 5 MiB or nested deeper than 32 levels are refused;
  unknown formats, schemas above the current one, and more than 1,000 rules or
  64 custom gestures are refused after decoding. Planning is pure and runs off
  the main actor: nothing is launched, opened, resolved, or fetched. Apps
  opened by path and file targets are flagged in the preview.
- **Applying.** Nothing changes until the user confirms. KeyFlow backs up the
  current settings first (bypassing the one-minute routine limit), then applies
  the plan as one revision. **Merge** adds new rules and gestures with fresh
  identifiers, turned off, and marks gestures Needs Retest; **Replace** swaps
  the exported sections and keeps calibration and the screenshot folder.
- **Backup browser.** The repository lists backups and set-aside files with
  counts only, restores one with the same set-aside semantics as Restore
  Newest Backup, and moves only set-aside files to the Trash; routine and
  pre-migration backups stay under automatic pruning.

## Alternatives considered

- **Exporting the raw configuration file.** Rejected: it would carry
  machine-specific data and revisions, and couldn't export a subset.
- **Applying imports enabled.** Rejected: an imported shortcut could run before
  the user has looked at it.

## Consequences

- No permission, network, or entitlement change. Exports are written with mode
  0600.
- The repository's archive APIs are `async` so they match the
  `ConfigurationStoring` protocol exactly; synchronous actor methods would lose
  to the protocol's async defaults in overload resolution.

## Validation and rollback

- Core tests cover excluded keys, the size and depth guard, every disposition,
  fresh identifiers and disabled state, schema 0 and current-plus-one
  rejection, migration of an older schema, Replace keeping calibration, and
  listing, restoring, and trashing archives against a temporary folder.
- Physical checks: export on one Mac and merge on another; restore a
  pre-migration backup; keep typing through an import and a restore.
- Rollback is a revert; export files are only written on request.
