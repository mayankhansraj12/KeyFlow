<p align="center">
  <img src="Resources/AppIconMaster.png" width="128" height="128" alt="KeyFlow app icon">
</p>

<h1 align="center">KeyFlow</h1>

<p align="center">
  Keyboard shortcuts, trackpad gestures, and fluid window switching for macOS.
</p>

<p align="center">
  <a href="https://github.com/mayankhansraj12/KeyFlow/actions/workflows/ci.yml"><img alt="CI status" src="https://github.com/mayankhansraj12/KeyFlow/actions/workflows/ci.yml/badge.svg"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-2563eb.svg"></a>
  <img alt="macOS 15 or later" src="https://img.shields.io/badge/macOS-15%2B-111827.svg">
  <img alt="Swift 6.2" src="https://img.shields.io/badge/Swift-6.2-f05138.svg">
</p>

<p align="center">
  <a href="https://github.com/mayankhansraj12/KeyFlow/releases/latest">
    <img alt="Download the latest published KeyFlow release" src="https://img.shields.io/badge/Download-latest%20release-0a84ff?style=for-the-badge&logo=apple&logoColor=white">
  </a>
</p>

<p align="center">
  <a href="docs/GETTING_STARTED.md">Getting started</a>
  ·
  <a href="docs/README.md">Documentation</a>
  ·
  <a href="CONTRIBUTING.md">Contribute</a>
</p>

KeyFlow is an open-source, native macOS utility for turning keyboard and
trackpad input into faster everyday workflows. It is local-first, designed to
fail safely, and built with SwiftUI, AppKit, Quartz, Accessibility, Core Audio,
and ScreenCaptureKit.

> [!IMPORTANT]
> Latest published release: KeyFlow `0.1.7`.
> This source tree: KeyFlow `0.2.0` (unreleased). Features marked
> *new in 0.2.0* — Gesture Studio, custom gestures, and trackpad calibration —
> are not in the 0.1.7 download. Raw multi-finger gestures use an isolated
> compatibility layer built on an undocumented macOS framework and remain
> experimental.

## Highlights

- **App-launch shortcuts** — record a global keyboard chord and choose the app
  it opens.
- **Continuous volume gestures** — use four- or five-finger vertical movement
  with configurable response time, speed, and step size.
- **Media and screenshot gestures** — assign multi-finger taps or clicks to
  mute, Play/Pause, full-screen capture, or interactive capture.
- **Gesture Studio** *(new in 0.2.0, unreleased)* — teach one-to-five-finger
  gestures, set a 50–99% minimum match score for each free-form path, and
  independently allow any path size or a full 360° of rotation. Edited gestures
  are retested in Test Lab before they run again, and single-stage gestures can
  be re-taught from new examples.
- **Trackpad calibration** *(new in 0.2.0, unreleased)* — tune fixed-gesture
  thresholds to your trackpad with replay-verified Quick or Full calibration.
- **Interactive window switcher** — navigate open windows in two dimensions
  with a persistent four-finger gesture.
- **Custom overlays** — personalize the Sound Bar and window-switcher
  appearance without mixing their settings.
- **In-app updates** *(new in 0.2.0, unreleased)* — KeyFlow checks GitHub
  Releases daily, shows what is new, and installs and relaunches itself after
  verifying the release signature, checksum, and code signature. Choose in the
  Updates tab whether it asks first (the default), downloads or installs
  automatically, or never checks on its own.
- **Local-first operation** — no account, analytics, advertising, or telemetry.
  The only network request is the update check, which you can turn off.
- **Safety by design** — input interception fails open, synthesized events are
  tagged, and all mappings can be paused from the menu bar.

See the complete [feature guide](docs/FEATURES.md) and
[implementation status](docs/IMPLEMENTATION_STATUS.md).

## Install

Download the DMG from
[the latest published KeyFlow release](https://github.com/mayankhansraj12/KeyFlow/releases/latest),
open it, and drag KeyFlow into Applications.

The published 0.1.7 release is not Apple-notarized. macOS may require you to
Control-click KeyFlow and choose **Open**, or approve it under
**System Settings → Privacy & Security**.

The first launch explains the permissions needed for enabled features. See
[Getting started](docs/GETTING_STARTED.md) for installation, permission, and
troubleshooting instructions.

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

More detail is available in [Building and releasing](docs/BUILDING.md).

## Permissions

| Permission | Why KeyFlow uses it |
|---|---|
| Accessibility | Run keyboard shortcuts (observe and suppress them), synthesize keyboard events, and raise selected windows |
| Input Monitoring | Requested in case macOS still blocks global input without it |
| Screen Recording | Optional; live previews in the window switcher, and an additional screenshot copy when macOS sends screenshots to Clipboard, Preview, Mail, or Messages |

KeyFlow processes input and window previews on your Mac. It does not transmit
them. Read the full [privacy policy](docs/PRIVACY.md).

## Project structure

```text
Sources/
├── KeyFlowApp/                  macOS app, UI, platform adapters, services
├── KeyFlowCore/                 domain, persistence, validation, matching
├── KeyFlowMultitouchBridge/     isolated raw-trackpad compatibility boundary
└── KeyFlowWindowServerBridge/   isolated exact-window focus boundary
```

Read [Architecture](docs/ARCHITECTURE.md) for runtime and dependency rules.

## Community

- Read [Contributing](CONTRIBUTING.md) before opening a pull request.
- Use [GitHub Issues](https://github.com/mayankhansraj12/KeyFlow/issues) for
  reproducible bugs and focused feature proposals.
- Follow the [Code of Conduct](CODE_OF_CONDUCT.md).
- Report vulnerabilities privately according to [Security](SECURITY.md).

## License

KeyFlow is available under the [MIT License](LICENSE). Third-party notices are
recorded in [Resources/ThirdPartyNotices.txt](Resources/ThirdPartyNotices.txt).
