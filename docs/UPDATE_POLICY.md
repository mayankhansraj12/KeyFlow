# Update and release-channel policy

## Update model

Latest published release: KeyFlow `0.6.0`. KeyFlow updates itself from GitHub
Releases starting with 0.2.0; 0.1.7 has no updater. The bundled `ReleasePolicy.plist` is the machine-readable
source of this contract (`ReleaseChannel` `github-releases`,
`AutomaticUpdatesEnabled` `true`); packaging and audit scripts reject an
artifact that contradicts it.

Moving from 0.1.7 to the first updater-capable release is a manual
replacement: download the DMG, quit KeyFlow, and replace the application
bundle. From then on, KeyFlow finds, verifies, and installs new releases
itself.

## What the user controls

The **Updates** page offers four modes. The default asks first:

| Mode | Scheduled check | Download | Install |
|---|---|---|---|
| Don't check automatically | never | when you choose Install | when you choose Install |
| Check daily and ask before installing *(default)* | daily | when you choose Install | when you choose Install |
| Download automatically, ask to relaunch | daily | automatic | when you choose Relaunch |
| Install updates automatically | daily | automatic | automatic; the new version starts at the next launch |

**Check for Updates…** is available from the menu-bar menu and the Updates page
in every mode. A scheduled check runs 45 seconds after launch at the earliest,
then at most once a day after a successful check, and an hour after a failed
one. A scheduled check shows its window without activating KeyFlow, so typing
in another app is not interrupted. **Skip This Version** hides one build from
scheduled checks; a manual check still shows it.

### Channels

*New in 0.7.0.* **Update channel** on the Updates page chooses **Stable**
(the default) or **Beta**. Stable offers only releases marked **Latest**.
Beta also offers early builds of new features, published as GitHub
prereleases tagged `v<version>-beta.<n>`, and moves to a stable release as soon
as it is the newest build. Switching back to Stable never installs an older
build: KeyFlow keeps the beta build until a newer stable release arrives.

## Feed and verification

Each release publishes `KeyFlow-update.json` beside its DMG and ZIP. Installed
copies read that asset from whichever release is marked **Latest** on
[GitHub Releases](https://github.com/mayankhansraj12/KeyFlow/releases/latest)
(the `KeyFlowUpdateManifestURL` in Info.plist), so only the Latest release is
offered. Copies on the beta channel read the same signed manifest from the
`beta-feed` release (the `KeyFlowUpdateBetaManifestURL`), which every release,
stable or beta, replaces with its own manifest. The file contains the exact
bytes of a JSON manifest (version, build number, minimum macOS version, ZIP
URL, size, and SHA-256, and release notes) and an Ed25519 signature over those
bytes.

Before anything is installed, KeyFlow requires all of the following:

1. The manifest is signed by a key listed in the app's
   `KeyFlowUpdatePublicKeys` (Info.plist), names `app.keyflow.desktop`, and
   uses a supported format.
2. Its build number is strictly greater than the running build, so a replayed
   or older manifest can never downgrade KeyFlow, and the Mac meets its minimum
   macOS version.
3. The ZIP comes from an HTTPS URL on `github.com` (redirects must stay HTTPS)
   and has exactly the signed size and SHA-256.
4. The archive contains exactly one application bundle whose identifier,
   version, and build match the manifest.
5. That bundle's code signature is valid for every architecture and nested
   component and satisfies the running copy's designated requirement: the same
   bundle identifier signed by the same certificate. This also keeps the macOS
   privacy permissions (Accessibility, Input Monitoring, Screen Recording)
   attached to the updated app.

Checks 4 and 5 run when the update is prepared and again immediately before it
is installed.

Requests are ephemeral (no cookies, cache, or credentials) and carry only a
`KeyFlow/<version>` user agent. KeyFlow sends no account, usage, or device
information; GitHub receives the Mac's IP address with each request, as with
any download.

## Installation

The verified app is extracted next to the installed one, on the same volume,
and the two bundles are exchanged with one atomic rename (`RENAME_SWAP`), so
the installed location always holds a complete app. The running process keeps
executing the old version until it relaunches; Relaunch goes through the
normal quit path, which finishes pending configuration writes first. The
replaced version is kept in
`~/Library/Application Support/KeyFlow/Updates/Previous/KeyFlow.app` and can
be restored by hand. Downloads are deleted after use and at the next launch.

*New in 0.7.0.* At the next launch, KeyFlow compares its build number with the
last one that ran, kept in its own preferences, and offers What's New when it
is higher, so every beta offers its notes too. The text is the version's
release notes, bundled as `ReleaseNotes.md` when the app is built. A new
installation and a downgrade only record the build.

KeyFlow does not install an update when it runs from a translocated (quarantined,
not yet moved) location or from a folder the user cannot write; it explains how
to update manually instead. Development builds, ad-hoc signed builds, and copies
without a configured key never check for updates; `KEYFLOW_DISABLE_UPDATES=1`
turns checks off for one launch.

Configuration files are migrated forward by the new version as usual.
Downgrades remain unsupported because a prior build may not understand a newer
configuration schema. For example, 0.2.0 migrates a 0.1.7 configuration from
schema 20 to schema 24, which 0.1.7 cannot read, 0.4.0 moves to schema
25, which 0.3.0 cannot read, 0.5.0 moves to schema 26, which 0.4.0 cannot read,
0.6.0 moves to schema 27, which 0.5.0 cannot read,
and 0.7.0 moves to schema 28, which 0.6.0 cannot read; keep a copy of the
configuration before trying a development build. Before a migration rewrites
the file, KeyFlow keeps a pre-migration copy in the `Backups` directory (the
three most recent are kept), so the previous file can be recovered by hand.

## Signing keys and releases

- **Update-signing key.** `Scripts/setup-update-signing.sh` creates the Ed25519
  key in `.local-signing/update-signing-key` (ignored by Git) and adds its
  public key to `Resources/Info.plist`. The private key is also stored as the
  `KEYFLOW_UPDATE_SIGNING_KEY` secret of the `production` environment. Back it
  up: without it no later release can be installed by the updater, and
  installed copies would need one manual update.
- **Rotation.** `KeyFlowUpdatePublicKeys` is a list. Add the new public key in
  one release while still signing with the old key; sign with the new key from
  the following release on.
- **Code-signing certificate.** Self-signed releases must satisfy
  `SelfSignedDesignatedRequirement` in `ReleasePolicy.plist`;
  `Scripts/release.sh` refuses to publish one that does not. Moving to a
  Developer ID certificate changes the designated requirement, so that one
  transition is a manual update and macOS asks for permissions again.
- **Publishing.** The Release workflow signs the app, writes and signs
  `KeyFlow-update.json` for the final ZIP (`Scripts/update-signing.swift`
  refuses a key the app does not trust), and publishes it with `--latest`. See
  [Building and releasing](BUILDING.md#credentialed-release-pipeline).

## Release qualification

Before a release is marked Latest, confirm on a test Mac running the previous
release:

1. no-update and offline behavior, including a failed check retried an hour
   later;
2. an update from the previous public build in each mode, with configuration,
   macOS permissions, and launch at login intact after relaunch;
3. rejection of a modified manifest, a modified ZIP, and an app signed by a
   different certificate;
4. a read-only installation folder and a translocated copy, which must report
   a manual-update path and leave the installed app unchanged;
5. recovery using the retained previous version.
