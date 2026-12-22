# Release checklist

## One-time setup

- Create the update-signing key with `Scripts/setup-update-signing.sh` and
  back up `.local-signing/update-signing-key` and the `.local-signing` signing
  keychain somewhere safe. Losing either means installed copies cannot accept
  the next release through the updater.
- For self-signed releases, store the release secrets with
  `Scripts/store-release-secrets.sh`.
- For Developer ID releases: register `app.keyflow.desktop` in the Apple
  Developer account, install a Developer ID Application certificate, record its
  Team ID, and store notarization credentials with
  `Scripts/store-notarization-credentials.sh` or the documented `production`
  secrets. Switching an existing self-signed install base to Developer ID is
  one manual update.
- Enable required reviewers for the GitHub `production` environment.
- Add each release signer's SSH public key to `.github/allowed_signers`
  through a reviewed pull request, or publish the OpenPGP release public key in
  the `RELEASE_TAG_GPG_PUBLIC_KEY` repository variable. The release preflight
  rejects a tag it cannot verify against one of them.
- Complete the physical-device matrix in `MULTITOUCH_COMPATIBILITY.md`.

## Source gate

- Working tree reviewed; no `.local-signing`, `.env`, `.p8`, `.p12`, or credentials tracked.
- README, documentation index, support policy, security policy, contribution
  guide, code of conduct, issue forms, and license match the candidate.
- GitHub description, topics, social preview, and public links match
  `GITHUB_PRODUCTION_CONTROLS.md`.
- Version/build numbers updated and unique.
- `CHANGELOG.md` heading changed from `Unreleased — <version>` to
  `<version> — <date>`, "Unreleased" removed from the title of
  `docs/RELEASE_NOTES_<version>.md`, and the version claims in README, Features,
  Implementation status, Support, Update policy, and Product direction moved to
  the new published release (`python3 Scripts/audit-documentation.py
  --require-released` passes).
- Create a signed annotated `v<CFBundleShortVersionString>` tag (or `v<version>-beta.<n>` for a beta) on the reviewed `main` commit and push both before building. The release preflight rejects a missing, lightweight, unsigned, untrusted, divergent, or unpushed tag.
- `Scripts/validate.sh` passes.
- `Scripts/qualify-local-package.sh` passes before the credentialed release build.
- CI passes on the exact release commit. The release workflow checks this
  through the GitHub API and stops before loading any secret if it did not.
- Privacy documentation and manifest match current behavior.
- Bundled `ReleasePolicy.plist` declares the `github-releases` channel with the
  updater enabled, and `Resources/Info.plist` lists the current update-signing
  public key in `KeyFlowUpdatePublicKeys`.
- `NSScreenCaptureUsageDescription`, product license, third-party notices, and the version's release notes (`ReleaseNotes.md`) are present in the packaged app.
- Schema migration and backup recovery tests pass.
- AddressSanitizer and ThreadSanitizer test runs pass on the release commit.

## Beta releases

- Promote `dev` to `main` as for a stable release, but leave the changelog
  section and release notes marked unreleased: a beta ships the draft notes.
  They are also bundled for What's New, which leaves out the title and
  `> [!WARNING]` callouts, so keep every draft remark in one of those.
- Give each beta a new, higher `CFBundleVersion`; the version string stays the
  upcoming release's.
- Create a signed annotated `v<version>-beta.<n>` tag on the `main` commit and
  push it. CI on `main` then publishes a GitHub prerelease, never marked
  Latest, and replaces the manifest in the `beta-feed` release.
- The stable release that follows uses `v<version>` with a higher build than
  every beta, so beta copies move to it.

## Build and distribution gate

Run the **Release** workflow from `main` with the signing mode you use, first
without publishing as a dry run, or locally (see
[Building and releasing](BUILDING.md#credentialed-release-pipeline)).

The pipeline must complete all of these automatically:

- Build arm64 and x86_64 executables and verify the universal result.
- Sign the app with Hardened Runtime (and, for Developer ID, a secure
  timestamp).
- Verify the app signature and bundle resources; for self-signed releases,
  confirm the designated requirement equals `SelfSignedDesignatedRequirement`.
- Developer ID only: notarize the app archive, staple the app, and pass
  Gatekeeper assessment.
- Create and sign the DMG (Developer ID only: notarize and staple it and pass
  Gatekeeper assessment).
- Write `KeyFlow-update.json` for the final ZIP, signed with a key the app
  trusts.
- Produce `SHA256SUMS` for the DMG, ZIP, and update manifest, using bare file
  names so `shasum -a 256 -c SHA256SUMS` works next to the downloads.
- Retain accepted JSON responses for both notarization submissions as workflow
  evidence (they are not published).
- Publish the DMG, ZIP, `KeyFlow-update.json`, `SHA256SUMS`, and
  `docs/RELEASE_NOTES_<version>.md`, marked as the Latest release
  (with its known limitations) through GitHub Releases. Do not add generated
  release artifacts to Git.

## Manual release-candidate checks

- Install from the DMG on a clean standard user account and complete the welcome
  guide; confirm an upgrade from the previous release does not show it.
- After that upgrade, confirm Overview and the menu-bar menu offer What's New
  without a window opening by itself, that opening or dismissing it lasts across
  a relaunch, and that the clean installation never offered it.
- Verify first-run permissions, permission refresh, and launch at login.
- Create, edit, disable, delete, and test mappings.
- Verify 3/4/5-finger taps and physical clicks, plus incremental 4/5-finger volume sweeps, on matrix hardware, including with a built-in trackpad and a Magic Trackpad connected together.
- Launch a second copy (for example a development build) while the installed app runs and confirm it reports that KeyFlow is already running and quits.
- Verify Play/Pause, full-screen screenshot, and custom selection screenshot triggers without tap/click double firing.
- Verify screenshot storage reports and preserves the current macOS target. With the additional copy enabled: Default Folder makes no second copy when macOS already saves files there; a custom folder receives a copy with the macOS file name; with a Clipboard/Preview/Mail/Messages target the copy is saved only while Screen Recording is granted, and the setting explains that otherwise.
- Verify the horizontal switcher in both directions, edge auto-repeat (selection stops at the grid edge and keeps stepping while the fingers are held near the trackpad edge, without wrapping), cancellation, exact-window activation, restoring minimized and hidden-app windows, a quick swipe-and-release before the list appears, closing on sleep, and icon-only behavior without Screen Recording.
- Verify continuous volume response and the KeyFlow Sound Bar at 0%, one-digit, two-digit, and 100% values for every percentage-alignment option.
- Corrupt a copy of the configuration and confirm backup recovery: the recovery notice appears, the damaged file is kept as `configuration.corrupt-<UTC time>.json`, and the read-only banner's Retry, Restore Newest Backup, and Reset to Defaults actions work when no backup can be decoded.
- Export diagnostics and verify that no mapping names, typed text, or action values appear.
- Upgrade from the prior public build without losing TCC permissions or configuration.
- Complete the release qualification in `UPDATE_POLICY.md`: install the
  candidate through the in-app updater from the previous updater-capable
  release in each update mode, and confirm a modified manifest, a modified ZIP,
  and an app signed by another certificate are all rejected.
- Run for at least one sleep/wake cycle, disconnect and reconnect a Magic Trackpad, and grant a missing permission while KeyFlow runs; confirm input recovers each time and inspect crashes and unified logs.

## External gates not satisfied by source code

- Apple Developer membership, registered bundle identifier, certificate, and notarization service availability.
- Physical Intel/Apple-silicon and trackpad hardware coverage.
- Hosting, privacy-policy URL, support channel, and release notes.
- Custody of the update-signing key and the release certificate; both must
  survive the maintainer's Mac.
