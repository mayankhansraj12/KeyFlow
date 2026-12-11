# GitHub production controls

Repository: `mayankhansraj12/KeyFlow`

Source-controlled controls include least-privilege workflows, immutable action SHAs, full-history secret scanning, sanitizer/coverage/package gates, CODEOWNERS, a production-risk PR template, and weekly GitHub Actions/Swift dependency checks.

## Workflows

**CI** (`.github/workflows/ci.yml`) runs on pushes and pull requests to `main`
and `dev`. Every macOS job selects Xcode explicitly with
`Scripts/select-xcode.sh` and restores a `.build` cache keyed on the Xcode
version, `Package.swift`/`Package.resolved`, and a hash of `Sources` and
`Tests`. Jobs run in parallel:

| Job | Gate |
|---|---|
| Validate sources and tests | `Scripts/validate.sh`, actionlint, gitleaks over the worktree and full history |
| Sanitizer (address), Sanitizer (thread) | functional suite under each sanitizer |
| Coverage floors | `Scripts/coverage.sh`; uploads the per-file report |
| Universal package | universal build, ad-hoc bundle, verification, isolated-home smoke launch, ZIP/DMG round trip, CI artifact |
| **Build, test, and package** | the required status check; always runs and passes only if every job above succeeded |

Superseded pull-request runs are cancelled; runs for pushes to `main` and
`dev` are never cancelled, so every promoted commit has a completed result.

**Promotion Policy** (`.github/workflows/promotion-policy.yml`) validates pull
requests into `main`, including when an existing pull request is edited or
retargeted.

**Release** (`.github/workflows/release.yml`) is a manual, serialized
workflow (one release at a time, never cancelled). Its `signing` input selects
`self-signed` (the KeyFlow release certificate, not notarized) or
`developer-id`. It also runs after every CI run on `main`: when CI succeeded
for a push whose commit carries the signed `v<version>` tag and that version
has no release yet, it releases that commit with self-signed signing and
publishes it; otherwise it stops after a short planning job. The run belongs
to `main`, so the protected `production` environment accepts it.

0. *Decide whether to release* — no secrets. For a CI-triggered run, checks
   the tag and the existing releases.

1. *Verify source and build* — no secrets, `contents: read`. Requires a
   successful CI run for the exact commit (GitHub API, fails closed), verifies
   the signed release tag against `.github/allowed_signers` or the
   `RELEASE_TAG_GPG_PUBLIC_KEY` variable, runs the preflight and
   `Scripts/validate.sh`, and builds the universal executable.
2. *Sign and package* — `production` environment secrets. Checks out the
   verified commit, checks the executable's SHA-256, imports the chosen
   certificate (and, for Developer ID, the API key) into a temporary keychain
   and deletes the files immediately, then runs only `Scripts/release.sh sign`
   (no tests or `swift build`), which also signs `KeyFlow-update.json` with
   `KEYFLOW_UPDATE_SIGNING_KEY`. The keychain is deleted when the job ends.
3. *Publish GitHub release* — only when requested; the only job with
   `contents: write`. It holds no signing secret and publishes the DMG, ZIP,
   `KeyFlow-update.json`, `SHA256SUMS`, and `docs/RELEASE_NOTES_<version>.md`
   as the Latest release, which is where installed copies look for updates.

## Public repository presentation

Treat the repository landing page as part of the product. Configure these values
through **Settings → General**:

- **Description:** `Native macOS menu-bar app for keyboard shortcuts, trackpad gestures, and fluid window switching. Open source, local-first, and self-updating.`
- **Topics:** `macos`, `macos-app`, `menu-bar-app`, `swift`, `swift6`,
  `swiftui`, `keyboard-shortcuts`, `trackpad`, `trackpad-gestures`,
  `gestures`, `multitouch`, `window-switcher`, `productivity`,
  `automation`, `open-source`, and `accessibility`.
- **Wiki:** disabled; documentation lives in [`docs/`](README.md).
- **Social preview:** upload
  [`assets/github-social-preview.png`](assets/github-social-preview.png).
- **Website:** leave this empty until an official KeyFlow site is deployed. Do
  not point it at an unrelated or temporary host.

Keep the README, release notes, screenshots, supported macOS versions, and
download links accurate for the latest public build. Publish binary downloads
through GitHub Releases with checksums; do not commit release artifacts to the
repository.

Recommended community features:

- Use Issues for reproducible bugs and scoped feature requests.
- Enable Discussions when there is enough maintainer capacity for usage and
  design questions.
- Keep private vulnerability reporting enabled for security issues.
- Add a repository banner or product website only when it has a stable owner
  and maintenance plan.

## Required repository settings

Configure these through an authenticated repository-owner session, then run `./Scripts/audit-github-production.sh`:

1. Protect both long-lived branches, `main` and `dev`. Require pull requests
   and `Build, test, and package`, require resolved conversations, include
   administrators, and forbid force-push/deletion on both branches. Require
   contributor branches to be current with `dev` and keep linear history on
   `dev`. Permit merge commits on `main` so each production promotion preserves
   the exact integrated `dev` history. Do not require `dev` to contain the
   previous release merge commit before another promotion: the source gate
   excludes other branches, while pull-request CI evaluates the proposed merge
   against the current `main` state.
   While the repository has only one push-capable maintainer, the approval
   count remains zero so changes are not made impossible to merge. As soon as
   a second maintainer is added, require at least one approving CODEOWNER
   review.
2. Require `Validate promotion source` on `main`. The metadata-only
   `pull_request_target` workflow executes the trusted definition from the
   protected base branch, has no repository permissions, and never checks out
   pull-request code. It permits only a pull request from the `dev` branch in
   this repository; a similarly named branch in a fork is rejected. `dev`
   accepts pull requests from contributor branches and forks after the normal
   CI gate passes.
3. Use one-way promotion: short-lived branches to `dev`, then `dev` to `main`.
   Squash or rebase focused changes into `dev` and merge the release pull
   request into `main` with a merge commit. Do not create routine
   `main`-to-`dev` synchronization pull requests. A merge commit can make GitHub
   report `dev` as one commit behind `main`; that release metadata does not
   indicate missing source changes.
4. Keep automatic head-branch deletion enabled for short-lived feature
   branches. Protection on `dev` prevents deletion after a production
   promotion.
5. Create a protected `production` environment. Add a reviewer who is
   independent of the release initiator when the team permits it, restrict
   deployment to protected branches, and add only the secret names listed by
   the audit script: `RELEASE_KEYCHAIN_PASSWORD` and
   `KEYFLOW_UPDATE_SIGNING_KEY`, plus `KEYFLOW_SELF_SIGNED_P12_BASE64` and
   `KEYFLOW_SELF_SIGNED_P12_PASSWORD` for self-signed releases
   (`Scripts/store-release-secrets.sh` sets all four) and/or the Developer ID
   and App Store Connect secrets. Optionally add the OpenPGP release public key as the
   repository variable `RELEASE_TAG_GPG_PUBLIC_KEY` (a variable, not a secret:
   the verification job deliberately has no secrets).
6. Enable private vulnerability reporting, secret scanning, and push protection.
7. Keep Dependabot alerts and security updates enabled. Target dependency pull
   requests at `dev`, review them through normal CI, and do not auto-merge
   release/signing dependencies.
8. Require signed commits/tags for release policy. The release preflight
   independently verifies the signed version tag against
   `.github/allowed_signers` (SSH) or the published OpenPGP key, and the exact
   pushed commit. Keep `.github/allowed_signers` limited to current release
   signers; CODEOWNERS review applies to it.
9. Do not allow the release workflow to publish until physical compatibility, the update qualification in `UPDATE_POLICY.md`, privacy/support/legal, and clean-install gates are signed off.

The audit reads setting state and secret names only. It never reads secret values. Repository settings are not treated as complete until its output is attached to the candidate evidence.
