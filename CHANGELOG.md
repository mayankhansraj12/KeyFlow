# Changelog

All notable user-facing and production changes are recorded here.

The first dated heading is the latest published release. An `Unreleased`
section describes the version this source tree builds; it is not available as
a download until it receives a date.

## Unreleased — 0.7.0

### Added

- A beta update channel: choose Beta on the Updates page to get early builds
  of new features, published as GitHub prereleases. Beta copies also receive
  every stable release, and switching back never installs an older build.

- Hyper Key (beta): Caps Lock becomes ✦, a modifier no app uses, for
  conflict-free shortcuts; a quick tap sends Escape.

- What's New: after an update, a banner on Overview and an item in the
  menu-bar menu offer the version's release notes, which are now bundled in
  the app. They stay available from the About page.

- Modifier taps: run a shortcut by tapping or double-tapping a left or right
  ⌘, ⌥, ⌃, or ⇧ key on its own. The key keeps working normally, and typing,
  clicking, scrolling, or Secure Input never counts as a tap.

- Repeat while held: a Press Keys shortcut can keep pressing its keys for as
  long as you hold it.

- Search on the Shortcuts page finds shortcuts by action, app, keys (⌘K or
  "command k"), and status.
- Duplicate copies a shortcut directly below the original, turned off.
- Shortcuts can be put in any order by dragging, or with Move Up, Move Down,
  Move to Top, and Move to Bottom in a shortcut's context menu and as
  VoiceOver actions.

- Keys are shown with the characters of your keyboard layout, such as ⌘Q for
  the key labelled Q on a French keyboard. Keypad and navigation keys have
  names too. Which physical key runs a shortcut doesn't change.

### Changed

- The configuration moves to schema 29 (schema 28 in the first beta). Earlier
  versions refuse it instead of misreading it.
- Swift compiler intermediates are ignored, so a stray compile can't leave
  files in the repository root.

## 0.6.0 — 2026-12-11

### Added

- Sequences: named lists of up to 16 actions with waits, run from any
  shortcut or custom gesture with Run Sequence.
- Insert Text types up to 2,000 characters without using the clipboard.
- Opt-in keyflow:// links let Shortcuts, Stream Deck, and scripts run allowed
  sequences, or pause and resume KeyFlow.

### Changed

- The configuration moves to schema 27. Earlier versions refuse it instead of
  misreading it.

## 0.5.0 — 2026-12-11

### Added

- Window layouts: shortcuts and Move Window actions that put the focused
  window in halves, quarters, thirds, or two thirds, maximize, center, or
  restore it, or move it to another display, with recommended ⌃⌥ shortcuts,
  size cycling, and an optional gap.
- Per-app shortcuts: limit a shortcut to some apps or exclude apps, with the
  same keys doing different things in different apps.
- Pause in These Apps: KeyFlow pauses itself while chosen apps are in front.
- The Trigger Inspector in Activity explains why a shortcut would or wouldn't
  run.

### Changed

- The configuration moves to schema 26. Earlier versions refuse it instead of
  misreading it.
- Shortcuts on the same keys are a conflict only when the apps they work in
  overlap.

## 0.4.0 — 2026-12-11

### Added

- An action library: keyboard shortcuts and custom gestures can press other
  keys, open links, files, and folders, control media and brightness, lock the
  screen or sleep the display, open Mission Control or the desktop, start the
  screen saver, mute the microphone, keep the Mac awake, and run shortcuts from
  the Shortcuts app.
- Backups and Transfer: export chosen settings to a file, preview and merge or
  replace them on another Mac, and restore, reveal, or remove stored backups.
- Emergency pause: pressing Escape five times within two seconds pauses every
  shortcut and gesture (on by default, in General).
- Safe start: after two launches in a row that didn't finish starting, KeyFlow
  starts paused and explains why.
- Diagnostics exports include how often macOS reset the keyboard event tap.

### Changed

- The configuration moves to schema 25. Earlier versions refuse it instead of
  misreading it.
- Shortcut rows show what each shortcut does, and **Open Now** is **Run Now**.

## 0.3.0 — 2026-12-11

### Changed

- A redesigned interface: a sidebar main window with an Overview page,
  consistent settings pages, a first-run welcome guide, and a clearer
  menu-bar menu with Pause and Resume.
- Gesture Studio opens on My Gestures, with toolbar actions and status badges
  in the Library, a step indicator in the creator, a gesture picker in Test
  Lab, and one action card shared by the creator and the sequence builder.
- Sound Bar and Gesture Studio settings are pages in the main window; the
  separate Sound Bar settings window is gone.
- Trackpad Calibration, Software Update, and alert windows share the new
  layout; release notes render headings and bullets.
- Keyboard shortcuts are matched through a prebuilt index in a tested Core
  engine, with key-path performance budgets.

### Added

- KeyFlow explains when another app's Secure Input (a password field or
  Terminal's Secure Keyboard Entry) stops keyboard shortcuts, on Overview and
  in General, and clears any half-finished shortcut when it turns on.

### Fixed

- A click KeyFlow hands back to an app can no longer take the place of a
  real click's release.

## 0.2.0 — 2026-12-11

### Added

- In-app software updates: KeyFlow checks GitHub Releases daily (or on
  Check for Updates…), shows the release notes, and installs and relaunches
  itself without a manual download. An Updates tab offers four modes, from no
  automatic checks to fully automatic installs; the default asks first. Each
  update must carry an Ed25519-signed manifest, match its SHA-256, and be
  signed by the same certificate as the installed app before it replaces it
  atomically; the previous version is kept.
- Gesture Studio: capture-first creation of one-to-five-finger custom gestures
  (tap, physical click, hold, movement, pinch/spread, rotation, sequential lift,
  and free-form paths), Live Touch, a non-executing Test Lab, two/three-stage
  sequences, a per-path 50–99% minimum match score, Library editing, and Test
  Lab requalification of edited gestures (shown as Needs Retest until they pass).
- Trackpad calibration in Quick and Full modes with replay-verified thresholds
  that can become more responsive or more deliberate, a calibration status and
  reset in Gesture settings, and a review note after macOS updates.
- Configuration recovery notice and a read-only mode with Retry, Restore
  Newest Backup, and Reset to Defaults when the configuration cannot be loaded.
- Every connected trackpad is used (for example a built-in trackpad and a
  Magic Trackpad together); the trackpad a touch starts on owns it until
  release.
- Only one copy of KeyFlow runs at a time; a second copy, such as a
  development build, says KeyFlow is already running and quits.
- Configuration alerts appear in the Sound Bar, Gesture Studio, and
  Trackpad Calibration windows when one of them is frontmost.
- Opt-in input signposts (`KEYFLOW_PERFORMANCE_SIGNPOSTS=1`) for frame
  delivery, recognition, main-thread dispatch, and click decisions.
- Configuration schemas 21–24: optional calibration profile, custom-gesture
  definitions, verification level, and explicit per-shape match requirement
  (see `docs/decisions/0003-gesture-configuration-schemas-21-24.md`).

### Release process

- Releases publish a signed `KeyFlow-update.json` with the DMG and ZIP. The
  Release workflow can sign with the KeyFlow release certificate (self-signed)
  or a Developer ID, and the release policy now declares the GitHub Releases
  update channel.

### Fixes

- **Gesture Studio** no longer swallows trackpad clicks system-wide: it holds
  the trackpad only while its window is frontmost, and clicks pass through
  unless a recording or test is waiting for one. Live Touch, Test Lab, and the
  sequence builder resume listening on their own after KeyFlow is resumed or
  the trackpad returns, and requalifying a gesture is no longer blocked by
  conflicts it already had.
- **Clicks:** KeyFlow no longer consumes a physical click based on outdated
  touch information, and a click consumed for a custom gesture that then
  fails is handed back to the app under the pointer when that is still safe.
- Custom one- and two-finger gestures and Hold gestures work right after
  launch, and a physical click is consumed only when a custom gesture is
  actually waiting for it.
- One physical gesture never runs both a built-in and a custom action. Lifting
  fingers one at a time is no longer read as a swipe, pinch, or rotation,
  fingers lifted together no longer match a sequential-lift gesture, and a
  shape gesture no longer matches almost any path.
- Editing how a saved gesture recognizes input no longer keeps it running
  untested; Re-teach is offered only for single-stage gestures; an unsupported
  saved gesture no longer blocks saving other gestures; conflicts are checked
  across every stage of a sequence.
- Keyboard shortcuts and trackpad gestures recover after sleep and wake, when
  a trackpad is reconnected, and shortly after a missing permission is granted.
  The event tap no longer waits on the main thread for trackpad clicks, and a
  stale suppressed click can no longer swallow a later mouse-up.
- **Configuration:** recovery never deletes a file (damaged, replaced, or reset
  files are kept beside the configuration); a missing file is restored from the
  newest backup; the pre-migration copy is no longer overwritten by the first
  save after an upgrade; items this version cannot use are kept unchanged
  instead of being dropped; rapid edits are combined and saved before quit,
  logout, or relaunch; two running copies can no longer overwrite each other.
- **Calibration** can make swipes more responsive as well as more deliberate,
  labels its result honestly, keeps your current settings unless you apply or
  remove a calibration, keeps accepted steps when one step runs out of
  attempts, and no longer holds the trackpad while you review results.
  Lifting too early in a resting, click, or stillness step now explains why
  and restarts that step cleanly.
- **Window switcher:** activation falls back to public APIs when private
  window focus is unavailable; the correct window is focused when an app has
  several similar windows; slow apps can no longer freeze the switcher;
  minimized and hidden-app windows are listed and restored; selection stops at
  the grid edge and keeps moving while you hold near the trackpad edge; the
  switcher closes on sleep; thumbnails are discarded when Screen Recording is
  revoked. The window list loads in the background, so a slow app no longer
  delays the overlay or input, and a quick swipe-and-release still activates
  the selected window. Windows KeyFlow cannot identify exactly appear as one
  card per app instead of activating the wrong window.
- **Keyboard shortcuts** must include ⌘, ⌃, or ⌥ (F1–F20 may stand alone), so a
  single key can no longer stop typing everywhere; shortcut recording ends after
  15 seconds or when KeyFlow loses focus; holding a shortcut no longer launches
  its app repeatedly.
- **Screenshots:** the Default Folder copy no longer duplicates a file macOS
  already saved there; copies keep the macOS file name; copies for Clipboard,
  Preview, Mail, or Messages explain that they need Screen Recording; delivery
  to Preview works when Preview is already open; a copy that waits for the
  floating thumbnail no longer picks up a later screenshot.
- **Launch at login** shows when macOS requires approval in System Settings ›
  General › Login Items, and the Sound Bar follows light and dark appearance
  changes.

### Build and release

- Version 0.2.0 (build 9) for in-development builds, so local artifacts no
  longer carry the published 0.1.7 name.
- Release workflow split into a secret-less verification/build job, a signing
  job, and a publishing job; release tags are verified against
  `.github/allowed_signers`; the release requires a successful CI run for the
  commit and publishes the DMG, ZIP, and `SHA256SUMS`.
- CI runs validation, AddressSanitizer, ThreadSanitizer, coverage, and
  packaging as parallel cached jobs on an explicitly selected Xcode, and
  smoke-launches the packaged app with an isolated home.
- Stricter audits: import bans cover attributes, access levels, and scoped
  imports; documentation links, anchors, and release claims are checked; the
  test audit understands raw strings and rejects disabled suites and constant
  assertions.
- The privacy manifest declares the required-reason APIs KeyFlow uses.

### Compatibility

- Opening a 0.1.7 configuration migrates it to schema 24, keeping a
  pre-migration copy in `Backups`. KeyFlow 0.1.7 cannot read a migrated
  configuration, so downgrading is unsupported.
- Custom gestures created by earlier 0.2.0 development builds show Needs Retest
  and do not run until they pass Test Lab once; calibration from those builds
  returns to production defaults until you calibrate again (see
  `docs/decisions/0004-recognizer-and-calibration-algorithm-version-2.md`).

## 0.1.7 — 2026-07-16

### Added

- App-launch keyboard shortcuts with a native application chooser.
- Dedicated gesture feature menus and an independently configured interactive window switcher.
- Customizable Sound Bar with percentage alignment and custom hue selection.
- Optional Dock visibility with controlled relaunch behavior.
- Production metadata, license packaging, coverage floors, sanitizer CI, and universal CI packaging.

### Improved

- Multi-axis window-switcher navigation, live-window filtering, thumbnail caching, and overlay layout.
- Continuous volume response and lower-overhead gesture, media, screenshot, and switcher paths.
- Configuration migration durability, corrupt-primary repair, rolling backups, and owner-only storage permissions.
- Permission status refresh, singleton main-window presentation, documentation, and release automation.

### Distribution status

- Published KeyFlow as open source under the MIT License.
- Published the universal `KeyFlow-0.1.7.dmg` through GitHub Releases.
- The free DMG is not Apple-notarized; Developer ID signing, notarization, and
  the remaining physical multitouch gates are documented in
  `docs/RELEASE_CHECKLIST.md`.
