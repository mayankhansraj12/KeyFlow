# ADR 0012: Offer a beta update channel through GitHub prereleases

- Status: Accepted
- Date: 2026-12-21
- Owners: KeyFlow maintainers
- Related issue or pull request: Beta channel for 0.7.0

## Context

The next features (Hyper Key, modifier taps, mouse buttons) change how keys and
clicks reach other apps. They need real-world testing on many keyboards and
mice before every user gets them, which the single stable feed can't provide.

## Decision

- **Releases.** A beta is a signed annotated `v<version>-beta.<n>` tag on a
  `main` commit. CI on `main` publishes it as a GitHub prerelease, never
  marked Latest, with the draft release notes. Its build number is higher than
  every earlier build; the version string stays the upcoming release's. The
  release preflight checks the beta tag like a stable one but skips only the
  "notes must be finalized" checks.
- **Feeds.** Stable copies keep reading the update manifest of the release
  marked Latest, which is never a prerelease. Beta copies read the manifest
  attached to the `beta-feed` release. Every release, stable or
  beta, replaces that file, so beta copies move to stable as soon as it is the
  newest build. Both feeds carry the same Ed25519-signed manifest format and
  every existing check applies unchanged.
- **Client.** An **Update channel** setting (stored in user defaults, default
  Stable) selects the feed. The evaluator only offers newer builds, so leaving
  beta keeps the current build until stable catches up and never downgrades.

## Alternatives considered

- **Betas from `dev`.** Rejected: the release workflow's production
  environment and tag checks are tied to `main`, and duplicating them for
  another branch would double the security surface.
- **Querying the GitHub API for the newest prerelease.** Rejected: it adds an
  unauthenticated API dependency with rate limits; a fixed asset URL needs
  none.

## Consequences

- A `beta-feed` prerelease exists permanently on the repository; its notes say
  not to download from it.
- No new permission or network destination: both feeds are on github.com.

## Validation and rollback

- App tests check the feed choice per channel, the stored preference, that an
  insecure beta URL is ignored, and that an older build is never offered.
- The tag classification and beta tag selection were checked in bash and zsh.
- Rollback: switching to Stable, or removing the beta URL from Info.plist,
  sends every copy back to the stable feed.
