# KeyFlow documentation

This public documentation covers shipped behavior, stable architecture,
contribution requirements, privacy, and reproducible release procedures. It
describes KeyFlow 0.2.0, the latest published release; features new in 0.2.0
are marked as such.
Frequently changing internal plans and release-owner working notes are kept
outside the public repository.

## For users

- [Getting started](GETTING_STARTED.md) — install KeyFlow, grant permissions,
  and create the first shortcut.
- [Feature guide](FEATURES.md) — supported shortcuts, gestures, screenshots,
  Sound Bar, and window switching.
- [Privacy](PRIVACY.md) — local data, permissions, diagnostics, and thumbnail
  handling.
- [Support](SUPPORT.md) — troubleshooting and what to include in an issue.
- [Release notes for 0.7.0 (unreleased draft)](RELEASE_NOTES_0.7.0.md) — what
  the version in development adds.
- [Release notes for 0.6.0](RELEASE_NOTES_0.6.0.md) — changes and limitations
  in the latest published release.
- [Release notes for 0.5.0](RELEASE_NOTES_0.5.0.md) — the previous release.
- [Release notes for 0.4.0](RELEASE_NOTES_0.4.0.md) — the action library.
- [Release notes for 0.3.0](RELEASE_NOTES_0.3.0.md) — the interface redesign.
- [Release notes for 0.2.0](RELEASE_NOTES_0.2.0.md) — the release that added
  in-app updates.
- [Release notes for 0.1.7](RELEASE_NOTES_0.1.7.md) — the first public release.
- [Update policy](UPDATE_POLICY.md) — how KeyFlow updates itself, and what it verifies first.

## For contributors

- [Building and releasing](BUILDING.md) — local app builds, universal DMGs, and
  credentialed release builds.
- [Architecture](ARCHITECTURE.md) — module boundaries, runtime flow, safety,
  and concurrency.
- [Performance](PERFORMANCE.md) — performance budgets and profiling procedure.
- [Implementation status](IMPLEMENTATION_STATUS.md) — completed behavior and
  known limitations.
- [Product direction](PRODUCT_PLAN.md) — product principles, public planning
  policy, and explicit non-goals.
- [Multitouch compatibility](MULTITOUCH_COMPATIBILITY.md) — experimental raw
  trackpad policy and hardware gate.
- [Architecture decisions](decisions/README.md) — durable decisions that
  contributors need in order to change cross-cutting behavior safely.

## For maintainers

These reproducible controls remain public because contributors and users can
independently inspect how artifacts and repository changes are qualified:

- [Release checklist](RELEASE_CHECKLIST.md)
- [GitHub production controls](GITHUB_PRODUCTION_CONTROLS.md)

Project-wide contribution, security, conduct, license, and change history live
at the repository root:

- [Contributing](../CONTRIBUTING.md)
- [Security](../SECURITY.md)
- [Code of Conduct](../CODE_OF_CONDUCT.md)
- [Changelog](../CHANGELOG.md)
- [MIT License](../LICENSE)
