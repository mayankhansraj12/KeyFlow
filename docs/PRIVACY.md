# Privacy

KeyFlow operates locally on the Mac. It does not contain analytics, advertising, telemetry, or network-based account services. Its only network access is the software-update check described in [Software updates](#software-updates), which you can turn off.

This policy describes KeyFlow 0.2.0. Calibration profiles, saved custom gestures, and update checks are new in 0.2.0; 0.1.7 has none of them.

## Data stored locally

- Mappings are stored in `~/Library/Application Support/KeyFlow/configuration.json`.
- A `.instance.lock` file in the same folder lets only one copy of KeyFlow run at a time. It contains only the process identifier of the running copy.
- The adjacent `Backups` directory keeps up to ten routine backups (at most one per minute while you edit, plus one for the first change after each launch) and the three most recent pre-migration copies made before an upgrade changes the file format.
- KeyFlow never deletes a configuration file to recover. A damaged file is renamed `configuration.corrupt-<UTC time>.json`; restoring a backup or resetting to defaults keeps the previous file as `configuration.replaced-<UTC time>.json` or `configuration.reset-<UTC time>.json`. These files stay beside the configuration until you remove them.
- Stored items this version cannot use, such as a gesture or calibration saved by another KeyFlow version, are kept unchanged in the file and stay inactive.
- If gesture calibration is applied, the configuration stores derived recognition thresholds, algorithm/profile versions, aggregate quality, completed trial kinds, the number of accepted trials, the date, and the macOS major version and build number (`ProductBuildVersion`). It does not store calibration frames or per-contact coordinates.
- Saved custom gestures store their name, bounded recognition parameters, assigned local action, qualification metadata, and coexistence policy. Historical definitions may retain a legacy safety-tested marker. A saved shape also stores a normalized 32-point centroid-path template, its size/rotation invariance choices, the trackpad's width-to-height ratio when it is not square, and its minimum match score (50–99% for gestures created or edited in 0.2.0); it does not store source examples, individual finger paths, or Test Lab attempts.
- KeyFlow's user defaults hold a small launch record (whether the last launch finished starting, and how many in a row did not) so it can start paused after repeated failed launches. It contains no settings or input.
- The Activity view keeps at most 100 execution results in memory and does not persist them.
- KeyFlow writes lifecycle and error diagnostics to macOS Unified Logging (subsystem `app.keyflow.desktop`). See [What KeyFlow logs](#what-keyflow-logs).

## Permissions

- Accessibility is used to observe and suppress configured shortcuts, post synthetic keyboard events, and raise the window chosen in the switcher. Keyboard shortcuts run through Accessibility.
- Input Monitoring is requested in case macOS still blocks global input without it; grant it if KeyFlow reports that global input is blocked.
- Screen Recording is optional. It renders window thumbnails in the interactive switcher, and it is needed to save an additional screenshot copy when macOS sends screenshots to Clipboard, Preview, Mail, or Messages. Without it, the switcher uses window titles and application icons, and screenshots still work without the extra copy.
- The first time a screenshot copy needs the folder macOS saves screenshots to (often Desktop) or a folder you chose in Documents, Downloads, or on an external or network volume, macOS may ask you to allow KeyFlow to access that folder. KeyFlow only lists recent screenshot files there and copies the one you just took.

KeyFlow's diagnostics export includes versions, aggregate mapping counts, runtime and permission state, and configuration storage state: the supported and stored schema, the load, save, and recovery outcome (including the name of a preserved file), and the number of stored items this version cannot use. It deliberately excludes mapping names, triggers, action values, typed text, and raw touch data.

The raw multi-finger compatibility provider reads trackpad contact geometry locally. Calibration, gesture creation, optional recognition re-teaching, Live Touch, and the saved-gesture Test Lab use exclusive non-executing routes: they cannot dispatch configured actions while inspecting or recording input. Gesture Studio releases input whenever its window is in the background. Calibration frames are bounded in memory and discarded when the calibration session ends; Studio example buffers are bounded in memory and destroyed when the Studio window closes (switching Studio tabs keeps an unsaved draft in memory until then). Raw contact frames, individual contact coordinates, and recorded examples are never written to disk or transmitted. The direct saved-gesture editor changes only persisted derived parameters and does not inspect touch input. Re-teaching asks for new examples because it cannot recover old raw traces. Only the derived configuration described above is persisted.

## Actions

- Links, files, and folders are handed to macOS to open with their default app. The update check remains KeyFlow's only network request; KeyFlow itself never fetches a link.
- Press Keys sends only the key combination you recorded, tagged so KeyFlow ignores it.
- Run Shortcut stores only the shortcut's name and runs it with `/usr/bin/shortcuts`; its output is discarded. Listing your shortcuts in the editor runs `shortcuts list` and keeps the names in memory only.
- Keep Mac Awake holds a named power assertion until you turn it off or quit KeyFlow.
- Logs never contain links, paths, keys, or shortcut names; they record only the action kind and an error category.

## Hyper Key

- With Hyper Key on, KeyFlow asks macOS to report Caps Lock as F18 and removes that mapping when you turn Hyper Key off, pause, or quit. Key presses are matched as they happen and are never stored or logged.

## Modifier taps

- KeyFlow observes ⌘, ⌥, ⌃, and ⇧ being pressed and released only while a modifier-tap shortcut is on. Only the latest press stays in memory, to recognize a tap; it is never stored or logged.
- Before a tap runs, KeyFlow asks macOS whether Secure Input is on and how long ago the last key press, click, drag, or scroll was. It learns only yes or no and the times, not which key or where.

## Sequences, Insert Text, and links

- Insert Text types through key events, never the clipboard, and its text never appears in logs or Activity. It stops while Secure Input is on.
- `keyflow://` links do nothing unless you turn them on, and then run only sequences you marked. A link carries no data, and KeyFlow doesn't record which app opened it.

## Apps in front and window layouts

- KeyFlow notices which app is in front, through a macOS notification that needs no permission, only to choose which shortcuts apply and whether to pause. The app's identifier stays in memory and is never logged or stored, except for apps you list yourself.
- Window layouts read and change only the position and size of the focused window. KeyFlow never reads window titles or contents; it keeps the previous position of up to 64 windows in memory so Restore works, and never writes it to disk or logs it.

## Emergency pause and Secure Input

- To detect the emergency pause, KeyFlow keeps the times of your last five Escape presses in memory for two seconds and never stores or logs them.
- KeyFlow checks once per second whether macOS Secure Input is on; it learns only yes or no, never which app turned it on.

## Export and import

- KeyFlow writes an export only when you ask, to the location you choose, readable only by you. It contains the sections you select (including shortcut names, keys, and action values) and never calibration, the custom screenshot folder, revisions, backups, or stored items this version can't use.
- Importing reads the chosen file once, keeps no copy, and runs, opens, or resolves nothing in it until you confirm, and even then merged items are added turned off.

## What KeyFlow logs

Unified Logging messages are kept by macOS on this Mac according to its normal log retention; KeyFlow does not upload them.

- **Logged in readable form:** lifecycle events, component and permission states, error categories and status codes, counts, selection indices, and process identifiers of windows KeyFlow activates.
- **Logged as private (redacted):** error descriptions, which can contain application, file, or folder names, and file paths. These values use the `private` log privacy level, so macOS records them as `<private>` unless private-data logging has been enabled on the Mac, for example by a configuration profile.
- **Never logged:** typed text, keyboard shortcut contents, mapping names, action values, raw trackpad frames, contact coordinates or gesture movement, recorded gesture examples, screenshots, and window titles or content.

## Software updates

Starting with 0.2.0, KeyFlow checks GitHub Releases for a newer version: by default once a day, and whenever you choose Check for Updates. Choose **Don't check automatically** in the Updates page to stop scheduled checks.

- A check downloads one small signed file (`KeyFlow-update.json`) from `github.com`; installing downloads the release ZIP from GitHub. Requests use no cookies, cache, or stored credentials, and send only a `KeyFlow/<version>` user agent. KeyFlow sends no account, usage, configuration, or device information. GitHub receives your IP address with each request, as with any download, under [GitHub's privacy statement](https://docs.github.com/site-policy/privacy-policies/github-general-privacy-statement).
- KeyFlow's own preferences store the chosen update mode, the time of the last check, a version you chose to skip, the last build that ran, and whether you have seen its release notes. The notes are part of the app; showing them uses no network.
- Downloads are kept in `~/Library/Application Support/KeyFlow/Updates` only until they are installed or discarded. The version an update replaced is kept in `Updates/Previous` so it can be restored.

## Window thumbnails

Window thumbnails are never written to disk or transmitted. They are held in a bounded 32 MB in-memory cache, removed when their source window leaves the current catalog, expire 120 seconds after capture, and are all discarded as soon as KeyFlow sees that Screen Recording is no longer granted.

## App bundle declarations

The app bundle declares why Screen Recording is requested through `NSScreenCaptureUsageDescription`. The bundled privacy manifest declares no tracking, tracking domains, or collected-data categories because KeyFlow has no analytics or network telemetry; the update check collects nothing. It declares the required-reason APIs KeyFlow uses, none of which leave the Mac:

| API category | Reason | Use |
|---|---|---|
| User defaults | `CA92.1` | KeyFlow's own preferences, such as Dock-icon visibility, the software-update mode, and whether the welcome guide was completed |
| System boot time | `35F9.1` | `systemUptime` timestamps that time gestures and stamp synthesized media-key events |
| File timestamps | `3B52.1` | Creation and modification dates in the screenshot folder you configured in macOS, to find the screenshot you just triggered and copy it to the folder you chose |

`Scripts/audit-production.sh` fails if the source uses a required-reason API category that the manifest does not declare.

KeyFlow also reads two macOS preference values that belong to the system rather than to KeyFlow, with `CFPreferencesCopyValue`: the screenshot settings in the `com.apple.screencapture` domain (save location, destination, file-name prefix, and floating-thumbnail setting) and the screenshot keyboard shortcuts in `com.apple.symbolichotkeys`. It reads them only to perform the screenshot actions you configured the way macOS would, never changes them, and keeps nothing derived from them. The manifest does not list this access because none of Apple's approved reasons for the user-defaults API category describes reading another domain's preferences, and declaring an inaccurate reason would be misleading.

The app bundle also explains folder access in `NSDesktopFolderUsageDescription`, `NSDocumentsFolderUsageDescription`, `NSDownloadsFolderUsageDescription`, `NSRemovableVolumesUsageDescription`, and `NSNetworkVolumesUsageDescription`, which macOS shows if it asks before KeyFlow reads a screenshot folder in one of those locations.
