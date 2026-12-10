# KeyFlow 0.2.0

Released 2026-12-11. KeyFlow 0.2.0 adds Gesture Studio, trackpad calibration, and
in-app updates. The previous release is [KeyFlow 0.1.7](RELEASE_NOTES_0.1.7.md).

## Highlights

- **Updates from inside KeyFlow.** KeyFlow checks GitHub Releases once a day
  (or when you choose Check for Updates…), shows what is new, and installs and
  relaunches itself — no more downloading the DMG for each release. Choose in
  the new Updates tab whether it asks first (the default), downloads
  automatically, installs automatically, or never checks on its own. Every
  update is signature- and checksum-verified and must be signed by the same
  developer as your copy, so your settings and macOS permissions carry over.
  Updating from 0.1.7 to 0.2.0 is the last manual download.
- **Gesture Studio.** Teach one-to-five-finger custom gestures by performing
  them. KeyFlow infers tap, physical click, hold, movement, pinch/spread,
  rotation, sequential-lift, or free-form path behavior from the first
  recording, checks later examples against it, replays the accepted examples,
  and checks conflicts before the gesture can be saved.
- **Free-form paths.** Learned paths are position-independent, can optionally
  ignore size or orientation (including full 360° alignment), and have their own
  50–99% minimum match score.
- **Sequences and Library.** Combine qualified gestures into two- or
  three-stage sequences; edit, duplicate, enable, and delete saved gestures;
  re-teach single-stage gestures; and try them in a non-executing Test Lab.
  Changing how a gesture recognizes input marks it Needs Retest until it
  passes Test Lab again.
- **Live Touch.** Visualize one to five contacts while learning how KeyFlow
  sees the trackpad.
- **Trackpad calibration.** Quick mode measures the enabled fixed gesture
  families; Full mode runs 22 controls across one to five contacts. Results can
  make swipes more responsive or more deliberate, are applied only when you
  choose, and appear with a status, review note, and reset in Gesture
  settings.
- **Multiple trackpads.** A built-in trackpad and a Magic Trackpad can be used
  together.
- **One running copy.** A second copy of KeyFlow, such as a development build,
  explains that KeyFlow is already running and quits.
- **Safer configuration.** KeyFlow never deletes a configuration file to
  recover, shows what it restored, keeps items it cannot use unchanged, and
  stays usable in read-only mode with Retry, Restore, and Reset if the
  configuration cannot be loaded.

## Fixes

- Gesture Studio no longer swallows trackpad clicks in other apps, and resumes
  listening on its own after KeyFlow is resumed or the trackpad returns.
- Physical clicks are never consumed on outdated touch information, and a
  click consumed for a gesture that then fails is handed back when safe.
- Configuration alerts appear in whichever KeyFlow window you are using.
- Custom one- and two-finger gestures and Hold gestures work right after
  launch; one physical gesture never runs two actions; staggered finger lifts
  are no longer read as movement.
- Input recovers after sleep, trackpad reconnection, and permission grants.
- Configuration edits are combined and saved before quit or relaunch, and
  recovery never deletes a file.
- The window switcher loads its window list in the background, restores
  minimized and hidden windows, keeps moving at the grid edge instead of
  wrapping, focuses the correct window, falls back to public APIs, and closes
  on sleep.
- Calibration explains an early lift and restarts that step cleanly.
- Keyboard shortcuts must include ⌘, ⌃, or ⌥ unless they use F1–F20, and
  shortcut recording ends after 15 seconds.
- Screenshot copies no longer duplicate files in the macOS screenshot folder,
  keep the macOS file name, and explain when Screen Recording is needed.

See the [changelog](../CHANGELOG.md) for the complete list.

## Installation and updates

KeyFlow 0.2.0 is a direct download for macOS 15 or later. Install it once from
the DMG, replacing 0.1.7; from then on KeyFlow offers new versions itself (see
the [update policy](UPDATE_POLICY.md)). The DMG is signed with the KeyFlow
release certificate but not Apple-notarized, so the first launch needs
**Open Anyway** in **System Settings › Privacy & Security**.

Opening an existing configuration migrates it to schema 24 and keeps a
pre-migration copy in `Backups`. KeyFlow 0.1.7 cannot read a migrated
configuration, so downgrading from 0.2.0 to 0.1.7 is unsupported. Custom
gestures and calibration created by earlier 0.2.0 development builds must be
retested in Test Lab or recalibrated before they take effect. Keep a copy of
`~/Library/Application Support/KeyFlow/configuration.json` before trying a
development build.

## Known limitations

- Raw multitouch, including Gesture Studio and calibration, uses an
  undocumented Apple framework and remains experimental pending the physical
  macOS/CPU/trackpad matrix.
- One- and two-finger custom gestures are limited to qualified discrete
  actions with late suppression.
- Window thumbnails require optional Screen Recording permission; the switcher
  falls back to app icons and titles.
- No Mac App Store build, scripts, import/export, mouse remapping, or
  app-specific action graphs are included. The updater installs only into a
  folder your account can write to, such as Applications.

See [Features](FEATURES.md), [Privacy](PRIVACY.md),
[Implementation status](IMPLEMENTATION_STATUS.md), and the
[changelog](../CHANGELOG.md) for more detail.
