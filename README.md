<p align="center">
  <img src="docs/assets/github-social-preview.png" width="820" alt="KeyFlow — shortcuts, gestures, and fluid window switching for macOS">
</p>

<p align="center">
  <strong>Keyboard shortcuts, trackpad gestures, and fluid window switching for macOS.</strong><br>
  Native, open-source, local-first, and built to fail safe.
</p>

<p align="center">
  <a href="https://github.com/mayankhansraj12/KeyFlow/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/mayankhansraj12/KeyFlow?label=release&color=0a84ff&logo=github"></a>
  <a href="https://github.com/mayankhansraj12/KeyFlow/actions/workflows/ci.yml"><img alt="CI status" src="https://github.com/mayankhansraj12/KeyFlow/actions/workflows/ci.yml/badge.svg"></a>
  <a href="https://github.com/mayankhansraj12/KeyFlow/actions/workflows/release.yml"><img alt="Release pipeline" src="https://github.com/mayankhansraj12/KeyFlow/actions/workflows/release.yml/badge.svg"></a>
  <a href="https://github.com/mayankhansraj12/KeyFlow/releases"><img alt="Downloads" src="https://img.shields.io/github/downloads/mayankhansraj12/KeyFlow/total?color=16a34a&logo=apple&logoColor=white"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-2563eb.svg"></a>
</p>

<p align="center">
  <img alt="macOS 15 or later" src="https://img.shields.io/badge/macOS-15%2B-111827?logo=apple&logoColor=white">
  <img alt="Universal: Apple silicon and Intel" src="https://img.shields.io/badge/universal-Apple%20silicon%20%7C%20Intel-374151">
  <img alt="Swift 6.2" src="https://img.shields.io/badge/Swift-6.2-f05138?logo=swift&logoColor=white">
  <img alt="SwiftUI and AppKit" src="https://img.shields.io/badge/UI-SwiftUI%20%2B%20AppKit-0ea5e9">
  <a href="docs/UPDATE_POLICY.md"><img alt="Signed in-app updates" src="https://img.shields.io/badge/updates-signed%20%26%20verified-7c3aed"></a>
  <a href="docs/PRIVACY.md"><img alt="No telemetry" src="https://img.shields.io/badge/telemetry-none-0f766e"></a>
  <a href="CONTRIBUTING.md"><img alt="Pull requests welcome" src="https://img.shields.io/badge/PRs-welcome-ec4899"></a>
</p>

<p align="center">
  <a href="https://github.com/mayankhansraj12/KeyFlow/releases/latest">
    <img alt="Download KeyFlow for macOS" src="https://img.shields.io/badge/Download%20for%20macOS-latest%20release-0a84ff?style=for-the-badge&logo=apple&logoColor=white">
  </a>
</p>

<p align="center">
  <a href="docs/GETTING_STARTED.md">Getting started</a> ·
  <a href="docs/FEATURES.md">Features</a> ·
  <a href="docs/README.md">Documentation</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="CONTRIBUTING.md">Contributing</a> ·
  <a href="SECURITY.md">Security</a>
</p>

---

KeyFlow is an open-source, native macOS utility that turns keyboard and
trackpad input into faster everyday workflows: open apps with a keystroke,
change the volume with a swipe, capture the screen with a tap, glide between
windows, and teach KeyFlow gestures of your own. It is built with SwiftUI,
AppKit, Quartz, Accessibility, Core Audio, and ScreenCaptureKit, runs entirely
on your Mac, and updates itself from signed GitHub releases.

> [!IMPORTANT]
> Latest published release: KeyFlow `0.6.0`.
> This source tree: KeyFlow `0.7.0` (unreleased). Raw multi-finger gestures use
> an isolated compatibility layer built on an undocumented macOS framework and
> remain experimental.

## Contents

- [Highlights](#highlights)
- [Install](#install)
- [Staying up to date](#staying-up-to-date)
- [Permissions](#permissions)
- [Privacy and security](#privacy-and-security)
- [Build from source](#build-from-source)
- [Project structure](#project-structure)
- [Contributing and community](#contributing-and-community)
- [License](#license)

## Highlights

| | Feature | What it does |
|---|---|---|
| ⌨️ | **Keyboard shortcuts** *(action library new in 0.4.0)* | Record a global keyboard chord and choose what it does: open an app, file, or link, press other keys, control media and brightness, lock the screen, run a shortcut, and more. |
| ✦ | **Hyper Key** *(beta, new in 0.7.0)* | Turn Caps Lock into a modifier no app uses, for shortcuts that never clash; tap it for Escape. |
| 🔁 | **Sequences and links** *(new in 0.6.0)* | Run several actions in order from one shortcut, insert text, and let Shortcuts or Stream Deck run allowed sequences through opt-in keyflow:// links. |
| 🪟 | **Window layouts** *(new in 0.5.0)* | Snap the focused window to halves, thirds, and quarters, maximize, center, restore, or move it to another display, with recommended ⌃⌥ shortcuts. |
| 🎯 | **Per-app shortcuts** *(new in 0.5.0)* | Limit a shortcut to some apps or exclude apps, pause KeyFlow in games or remote desktops, and see why a shortcut didn't run. |
| 💾 | **Backups and transfer** *(new in 0.4.0)* | Export settings to a file, preview and merge them on another Mac, and restore earlier backups. |
| 🔊 | **Continuous volume gestures** | Four- or five-finger vertical movement with configurable response time, speed, and step size, shown in a customizable Sound Bar. |
| 📸 | **Media and screenshot gestures** | Multi-finger taps or clicks for mute, Play/Pause, full-screen capture, or interactive capture, with optional copies to a folder of your choice. |
| 🪟 | **Interactive window switcher** | Navigate open windows in two dimensions with a persistent four-finger gesture and live previews. |
| ✍️ | **Gesture Studio** *(new in 0.2.0)* | Teach one-to-five-finger gestures — taps, clicks, holds, swipes, pinches, rotations, free-form paths, and sequences — then try them in a non-executing Test Lab. |
| 🎯 | **Trackpad calibration** *(new in 0.2.0)* | Tune gesture thresholds to your trackpad with replay-verified Quick or Full calibration. |
| 🔄 | **In-app updates** *(new in 0.2.0)* | Daily checks of GitHub Releases, release notes, and a one-click install and relaunch after the release signature, checksum, and code signature are verified. |
| 🛡️ | **Safety by design** | Input interception fails open, synthesized events are tagged, every mapping can be paused from the menu bar, and KeyFlow tells you when another app's Secure Input hides key presses. |
| 🔒 | **Local-first** | No account, analytics, advertising, or telemetry. The only network request is the update check, which you can turn off. |

See the complete [feature guide](docs/FEATURES.md) and
[implementation status](docs/IMPLEMENTATION_STATUS.md).

## Install

1. Download the DMG from
   [the latest release](https://github.com/mayankhansraj12/KeyFlow/releases/latest).
2. Open it and drag **KeyFlow** into **Applications**.
3. Open KeyFlow from Applications. KeyFlow releases are signed but not
   Apple-notarized, so the first launch may need **Open Anyway** in
   **System Settings → Privacy & Security**.

The first launch explains the permissions needed for the features you enable.
[Getting started](docs/GETTING_STARTED.md) covers installation, permissions,
and troubleshooting.

## Staying up to date

You download KeyFlow once. From 0.2.0 on, it updates itself:

- **Check for Updates…** in the menu-bar menu or the **Updates** page looks for
  a new release right away.
- By default KeyFlow checks once a day and **asks before installing**. The
  Updates page can instead download automatically and ask to relaunch, install
  automatically, or never check on its own.
- Every update must carry an Ed25519-signed manifest, match its published
  SHA-256, and be signed by the same certificate as your copy before it
  replaces KeyFlow atomically. Your settings and macOS permissions carry over,
  and the previous version is kept.

Read the [update policy](docs/UPDATE_POLICY.md) for exactly what is verified.

## Permissions

| Permission | Why KeyFlow uses it |
|---|---|
| Accessibility | Run keyboard shortcuts (observe and suppress them), synthesize keyboard events, and raise selected windows |
| Input Monitoring | Requested in case macOS still blocks global input without it |
| Screen Recording | Optional; live previews in the window switcher, and an additional screenshot copy when macOS sends screenshots to Clipboard, Preview, Mail, or Messages |

## Privacy and security

KeyFlow processes input, gestures, and window previews on your Mac and never
transmits them. It keeps no analytics and logs no typed text, shortcut
contents, or touch data. Read the full [privacy policy](docs/PRIVACY.md) and
the [security policy](SECURITY.md); report vulnerabilities privately through
GitHub security advisories.

## Build from source

Requirements:

- macOS 15 or later
- Xcode 26 or later. The Command Line Tools package alone cannot build KeyFlow:
  the SwiftUI and swift-testing macro plug-ins ship only with Xcode.

```sh
git clone https://github.com/mayankhansraj12/KeyFlow.git
cd KeyFlow
xcodebuild -version   # must print Xcode 26 or later
./Scripts/validate.sh
./Scripts/build-app.sh
open dist/KeyFlow.app
```

If `xcodebuild -version` reports only the Command Line Tools, select Xcode with
`sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer`, or
prefix individual commands with
`DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer`.

Build the universal drag-to-Applications DMG. It is written to
`release/KeyFlow-<version>.dmg`, where `<version>` is the source version in
`Resources/Info.plist`:

```sh
./Scripts/build-local-dmg.sh
open release/KeyFlow-*.dmg
```

The first DMG build downloads two small, hash-pinned open-source build packages
into the ignored `.build` directory. The output is locally signed, universal
for Apple silicon and Intel, and verified before the script completes.

Every pull request runs validation, the full test suite, AddressSanitizer and
ThreadSanitizer runs, coverage floors, and a packaged smoke launch. Releases are
built, signed, and published by the release pipeline once CI passes on a
signed version tag. See [Building and releasing](docs/BUILDING.md).

## Project structure

```text
Sources/
├── KeyFlowApp/                  macOS app, UI, platform adapters, services, updater
├── KeyFlowCore/                 domain, persistence, validation, matching, update verification
├── KeyFlowMultitouchBridge/     isolated raw-trackpad compatibility boundary
└── KeyFlowWindowServerBridge/   isolated exact-window focus boundary
```

Read [Architecture](docs/ARCHITECTURE.md) for runtime and dependency rules.

## Contributing and community

- Read [Contributing](CONTRIBUTING.md) before opening a pull request; pull
  requests target `dev`.
- Use [GitHub Issues](https://github.com/mayankhansraj12/KeyFlow/issues) for
  reproducible bugs and focused feature proposals.
- Follow the [Code of Conduct](CODE_OF_CONDUCT.md).
- Get help with the [support guide](docs/SUPPORT.md).

## License

KeyFlow is available under the [MIT License](LICENSE). Third-party notices are
recorded in [Resources/ThirdPartyNotices.txt](Resources/ThirdPartyNotices.txt).
