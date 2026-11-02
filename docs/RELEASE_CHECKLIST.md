# Release checklist

## One-time setup

- Register `app.keyflow.desktop` in the Apple Developer account or replace it consistently before the first public release.
- Install a valid Developer ID Application certificate and record its 10-character Team ID.
- Store notarization credentials with `Scripts/store-notarization-credentials.sh`, or configure the protected `production` GitHub environment and documented release secrets.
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
- Create a signed annotated `v<CFBundleShortVersionString>` tag on the reviewed `main` commit and push both before building. The release preflight rejects a missing, lightweight, unsigned, untrusted, divergent, or unpushed tag.
- `Scripts/validate.sh` passes.
- `Scripts/qualify-local-package.sh` passes before the credentialed release build.
- CI passes on the exact release commit. The release workflow checks this
  through the GitHub API and stops before loading any secret if it did not.
- Privacy documentation and manifest match current behavior.
- Bundled `ReleasePolicy.plist` identifies the release as `manual` with
  automatic updates disabled.
- `NSScreenCaptureUsageDescription`, product license, and third-party notices are present in the packaged app.
- Schema migration and backup recovery tests pass.
- AddressSanitizer and ThreadSanitizer test runs pass on the release commit.

## Build and distribution gate

Run the **Developer ID Release** workflow from `main`, first without
publishing as a dry run, or locally:

```sh
DEVELOPER_ID_APPLICATION="Developer ID Application: Example Developer (TEAM_ID)" \
DEVELOPER_TEAM_ID="TEAM_ID" \
NOTARY_PROFILE="KeyFlow Notarization" \
./Scripts/release.sh
```

The pipeline must complete all of these automatically:

- Build arm64 and x86_64 executables and verify the universal result.
- Sign the app with Hardened Runtime and a secure timestamp.
- Verify the app signature and bundle resources.
- Notarize the app archive, staple the app, and pass Gatekeeper assessment.
- Create and sign the DMG.
- Notarize and staple the DMG and pass Gatekeeper assessment.
- Produce `SHA256SUMS` for the DMG and ZIP, using bare file names so
  `shasum -a 256 -c SHA256SUMS` works next to the downloads.
- Retain accepted JSON responses for both notarization submissions as workflow
  evidence (they are not published).
- Publish the DMG, ZIP, `SHA256SUMS`, and `docs/RELEASE_NOTES_<version>.md`
  (with its known limitations) through GitHub Releases. Do not add generated
  release artifacts to Git.

## Manual release-candidate checks

- Install from the DMG on a clean standard user account.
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
- Run for at least one sleep/wake cycle, disconnect and reconnect a Magic Trackpad, and grant a missing permission while KeyFlow runs; confirm input recovers each time and inspect crashes and unified logs.

## External gates not satisfied by source code

- Apple Developer membership, registered bundle identifier, certificate, and notarization service availability.
- Physical Intel/Apple-silicon and trackpad hardware coverage.
- Hosting, privacy-policy URL, support channel, and release notes.
- An automatic-update signing key and feed; releases remain manually updated
  until the gates in `UPDATE_POLICY.md` pass.
