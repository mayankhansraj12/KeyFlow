# Feature guide

This guide describes KeyFlow `0.7.0` (unreleased), the version this source tree
builds. Latest published release: `0.6.0`. Sections marked *New in 0.2.0* were
not part of 0.1.7; the [changelog](../CHANGELOG.md) lists what changed.

KeyFlow focuses on a polished set of keyboard, audio, screenshot, and
window-switching workflows. The project intentionally keeps unsupported
BetterTouchTool-scale features out of the editor until their runtime and safety
models are implemented.

## Main window

*New in 0.3.0.* A first launch shows a short welcome guide (see
[Getting started](GETTING_STARTED.md#first-launch)). The main window opens on **Overview**, which shows whether
KeyFlow is active, anything that needs your attention (such as a missing
permission or a shortcut conflict) with a button to fix it, a card for each
feature, quick switches for the most-used settings, and recent activity. The
other pages are listed in a sidebar: Shortcuts under
Keyboard, with Hyper Key, Window Layouts, and Sequences; Gestures, Sound Bar, and Window Switcher under Trackpad; and General,
Permissions, Backups and Transfer, Activity, Updates, and About under KeyFlow. **General** holds launch at
login, Dock and menu-bar icon choices, Pause KeyFlow, and engine status. **Go** in the menu bar (⌘1–⌘9) opens a
page directly. The bottom of the sidebar shows whether KeyFlow is active, with
a button to pause or resume it. A notice at the top of a page explains when its
feature is waiting for a permission or the trackpad.

## Keyboard shortcuts

Keyboard mappings record a global chord using Command, Option, Control, Shift,
and Fn modifiers. Each mapping runs one action from the action library and can
optionally suppress the original shortcut.

A shortcut must include ⌘, ⌃, or ⌥; Shift and fn alone do not count, because a
key with only those would stop typing in every app. F1–F20 are the only keys
that may stand alone. Recording pauses every mapping while it waits for a
chord, so it stops after 15 seconds or as soon as KeyFlow is no longer the
active app.

*New in 0.7.0.* Keys are shown with the characters of your current keyboard
layout and update when you switch. With a layout without Latin letters or an
input method, such as Russian or Japanese, KeyFlow shows the last Latin layout
used. A shortcut belongs to the physical key, so switching layouts never moves
it.

Current keyboard mappings do not support scripts, key sequences, or separate
actions for tapping and holding one key.

### Modifier taps

*New in 0.7.0.* A shortcut can run when you tap or double-tap a modifier key on
its own. In the shortcut's settings, set **Triggered by** to **Tap a Modifier**
or **Double-Tap a Modifier**, then choose one of the eight keys: the left or
right ⌘, ⌥, ⌃, or ⇧. The key still works normally with other keys, so there is
nothing to reserve.

A tap is a press of at most a quarter of a second with nothing else held; the
second tap of a double tap must begin within 0.3 seconds. Typing, clicking,
dragging, scrolling, or a trackpad gesture in between cancels it. One key can
have a tap or a double tap, not both in the same app. Taps don't work while
Secure Input is on.

### Find and arrange shortcuts

*New in 0.7.0.* The search field on the Shortcuts page shows the shortcuts that
match every word you type, ignoring case and accents. It looks in the action,
the names of the apps a shortcut is limited to, its keys, and its status: `⌘K`,
`command k`, `option`, `off`, and `conflict` all work. Adding a shortcut clears
the search.

**Duplicate**, in a shortcut's context menu and its editor, adds a copy
directly below the original with the same action, keys, and apps. The copy is
turned off, so it can't conflict or run until you turn it on.

Drag a shortcut by the grip at its left edge to move it, or use **Move Up**,
**Move Down**, **Move to Top**, and **Move to Bottom** in its context menu;
VoiceOver offers the same moves as actions. The order is your own arrangement.
It affects what runs only when shortcuts with the same keys and the same
**Works in** choice conflict: the first one runs. The order can't be changed
while a search is active.

### Action library

*New in 0.4.0.* Keyboard shortcuts and custom gestures that run once choose
their action from one menu, grouped by kind:

- **Apps, files, and links:** Open Application, Open File or Folder (with its
  default app), and Open Link (any web, mail, or app link; `file:` and
  `javascript:` links are refused).
- **Keyboard:** Press Keys sends one recorded key combination, such as ⌘⇧V,
  once. KeyFlow sends exactly the recorded modifiers, so keys still held from
  the shortcut don't leak into it, and KeyFlow never reacts to keys it sends.
  *New in 0.7.0:* with **Repeat while held** on, holding the shortcut keeps
  pressing the keys at your Mac's key repeat speed. It is available for
  shortcut keys that are reserved for KeyFlow.
- **Media:** Play / Pause, Mute / Unmute, and Media Control (Next Track,
  Previous Track, Brightness Up, Brightness Down).
- **System:** Lock Screen, Sleep Display, Mission Control, Show Desktop, Start
  Screen Saver, Mute / Unmute Microphone, and Keep Mac Awake On / Off. While a
  Keep Mac Awake action holds the Mac awake, Overview and the menu bar say so
  and offer to turn it off; quitting KeyFlow always releases it.
- **Screenshots:** Screenshot and Custom Screenshot.
- **Automation:** Run Shortcut runs a shortcut from the Shortcuts app by name.
  Its output is discarded, it is stopped after a minute, and the editor marks a
  shortcut that no longer exists as **Missing**.

Opening an app, file, link, or shortcut ignores a repeat of the same action
while the first is still running. **Run Now** in the shortcut editor runs the
action once.

### Hyper Key

*New in 0.7.0, beta.* **Hyper Key** (under Keyboard) turns Caps Lock into ✦, a
modifier no app uses: hold Caps Lock and press a key to run a ✦ shortcut, and
record one on the Shortcuts page by holding Caps Lock while recording. Keys
pressed with ✦ never type into apps. A quick tap of Caps Lock on its own sends
Escape (optional). While Hyper Key is on, Caps Lock doesn't switch letter case.

KeyFlow does this by asking macOS to report Caps Lock as F18, and removes that
mapping when you turn Hyper Key off, pause KeyFlow, or quit. It won't turn on
if another app or Keyboard settings already remaps Caps Lock.

### Per-app shortcuts

*New in 0.5.0.* **Works in** in the shortcut editor limits a shortcut to some
apps (**Only These Apps**) or excludes some (**All Apps Except**). The same keys
can do different things in different apps: in an app named by an Only These
Apps shortcut, that shortcut wins; elsewhere an All Apps Except shortcut, then
an everywhere shortcut, runs. Shortcuts on the same keys are reported as a
conflict only when the apps they work in overlap. Spotlight and other panels
don't change the app in front, so shortcuts pressed over them use the rules of
the app behind.

**Pause in These Apps** in General lists apps where KeyFlow pauses every
shortcut and gesture while the app is in front, for example a game, a virtual
machine, or a remote desktop.

**Why Didn't My Shortcut Run?** in Activity records a shortcut and lists, step
by step, what would stop it or which shortcut would run in the last app you
used. Nothing is stored.

## Sequences and Insert Text

*New in 0.6.0.* The **Sequences** page (under Keyboard) holds named lists of up
to 16 actions, each with an optional wait of up to 10 seconds (30 seconds in
total). A shortcut or custom gesture runs one with **Run Sequence**; a sequence
can't run another sequence. If it's triggered again while running, it either
ignores the repeat or starts over. At most four sequences run at once, each for
up to a minute; the first step that fails stops the run, and pausing KeyFlow
stops every sequence. **Run Now** tests one.

**Insert Text** types up to 2,000 characters as if from the keyboard, in any
shortcut, gesture, or sequence. It never uses the clipboard and stops if
another app's Secure Input turns on.

### Links from other apps

**Allow keyflow:// links** (off by default) lets Shortcuts, Stream Deck, shell
scripts, and web pages open `keyflow://run/<id>` to run a sequence you marked
**Allow links**, or `keyflow://pause` and `keyflow://resume`. Links carry no
text, links, or keys; at most five are accepted per second; and `resume` lifts
only a pause a link set. The editor shows each sequence's link, and warns when
a sequence that links may run types text or presses keys.

## Window layouts

*New in 0.5.0.* The **Window Layouts** page (under Keyboard) gives each layout
a shortcut: halves, quarters, thirds, two thirds, Maximize, Center, Restore,
and Next or Previous Display. **Add Recommended…** adds ⌃⌥ shortcuts (arrows,
Return, C, Delete, and U, I, J, K) only where those keys are free. Layouts are
also **Move Window** actions, so a custom gesture can run one.

Pressing a half again within two seconds cycles it through one half, two
thirds, and one third (or moves it to the next display, if chosen in
**Behavior**). **Gap between windows** leaves up to 32 points between windows
and at the screen edges. **Restore** puts a window back where it was before
KeyFlow last moved it. Window layouts need Accessibility access. Full-screen
windows, moving between Spaces, and snapping by dragging aren't supported.

## Audio and media gestures

### Volume

Use a four- or five-finger vertical gesture to change system output volume
continuously.

Configuration includes:

- response delay from none through 500 ms;
- volume step of 1%, 2%, or 5%;
- movement speed;
- a separately configured Sound Bar, on its own **Sound Bar** page, with theme,
  surface, background, level color (including a custom color), opacity, corner
  radius, border, and percentage alignment, and a live preview you can also
  show on screen.

### Mute / Unmute

Assign an available three-, four-, or five-finger tap or physical click.

### Play / Pause

Assign an available three-, four-, or five-finger tap or physical click to
control the active media application.

## Screenshots

### Screenshot

Captures the complete screen through the native macOS screenshot behavior.

### Custom Screenshot

Opens the native macOS capture interface for selecting a region or window.

Both actions preserve the destination configured by macOS (a folder,
Clipboard, Preview, Mail, or Messages). KeyFlow can optionally save an
additional file copy:

- **Default Folder** is the folder macOS saves screenshot files to. If macOS
  already saves screenshot files there, no copy is made, so a screenshot never
  lands twice in the same folder.
- **Custom Folder** is a folder you choose.

When macOS saves screenshots as files, KeyFlow waits for the file macOS writes
and copies it under the same name (adding a number if that name is taken). If
the floating thumbnail is showing, macOS writes the file only after the
thumbnail goes away, and the copy follows then. A delayed copy accepts only
files captured at the time of the request, judged by the time macOS writes into
the screenshot file name (or by the file's creation date when the name carries
no time), copies at most the expected number of files, and stops after the
first match. If you removed the date and time from screenshot names and the
file appears well after the request, it is not copied. When macOS sends screenshots to
Clipboard, Preview, Mail, or Messages, KeyFlow captures the copy itself, which
requires the optional Screen Recording permission; without it, the screenshot
still works but no copy is saved, and the setting says so.

## Interactive window switcher

A four-finger horizontal gesture opens a persistent overlay. KeyFlow reads the
window list in the background, so a slow app cannot stall input; the overlay
appears as soon as the list is ready, and movement made before then is applied
when it appears. If you release before the list is ready, KeyFlow waits up to
300 ms and then activates the window your movement selected, or does nothing.
While the gesture remains active, movement can navigate left, right, up, down,
or diagonally through the adaptive grid. Selection stops at the edges of the grid instead of
wrapping around; holding the fingers near the edge of the trackpad keeps
stepping in that direction, so every card stays reachable at any speed.
Releasing activates the selected window.

Minimized windows and windows of hidden apps are listed; choosing one restores
it. Windows on other Spaces are not listed. If macOS does not let KeyFlow
identify a window exactly and it cannot be matched unambiguously (for example
tabbed windows of a hidden app), it appears as one card for the app, without a
preview, that brings the app forward; it counts as a success only if the app
actually comes forward. When the cards are too narrow for
readable titles, the selected window's title appears in a caption below the
grid. The switcher closes without activating anything when the Mac sleeps, the
displays sleep, or another user session becomes active.

Configuration includes:

- compact, balanced, and large card sizes;
- movement speed from 0.25× to 2.5×;
- standard applications or the broader eligible-open-app catalog;
- preview presentation and application/window labels;
- selection color and overlay appearance.

Screen Recording is optional. When granted, previews are captured on demand
and kept in a bounded in-memory cache for at most 120 seconds after capture.
Without it, the switcher remains usable with icons and titles, and any cached
previews are discarded as soon as KeyFlow sees that the permission is no
longer granted.

System surfaces such as Dock, Control Center, and temporary volume HUD windows
are excluded.

## Gesture Studio and trackpad calibration

*New in 0.2.0.*

### Teaching a gesture

Gesture Studio can teach bounded custom tap, physical-click, hold, movement,
pinch/spread, rotation, sequential-lift, and centroid-shape definitions with
one through five contacts where the inferred family supports them.

Creation is capture-first. The user chooses a name and finger count, then
performs the gesture. After the first complete release, KeyFlow
deterministically infers the supported gesture family, direction, and path
behavior and presents that learned result for review. There is no preset
direction or pattern menu. Movement, path, scale, rotation, and stillness are
measured only from frames in which every finger is down, and lifting a finger
never adds motion: a recognizer must activate while all fingers are on the
trackpad. Non-linear group trajectories become normalized custom paths;
straight and diagonal trajectories, spacing changes, rotations, clicks, holds,
taps, and separate finger lifts use their bounded specialized recognizers.

A **sequential lift** must lift one finger at a time, at least 100 ms apart,
while teaching. When the saved gesture runs, lifts at least 50 ms apart are
accepted, so it still matches when performed somewhat faster. Fingers lifted
together never match a sequential-lift gesture.

Teaching is evidence-driven:

- the first complete example is analyzed without a preselected intent;
- later examples are validated against the learned pattern immediately;
- rejected examples show the observed failure and do not count;
- the next recording starts only after explicit confirmation;
- after the final accepted example, the fixed draft is replayed against those
  same teaching examples and checked for conflicts automatically;
- ordinary creation has no negative-capture or counterexample stage;
- per-attempt outcomes and bounded measurements remain visible through review;
- teaching and Test Lab sessions execute no configured actions.

While Studio is recording or testing, KeyFlow's own gestures are paused. Studio
holds the trackpad only while its window is frontmost: moving it to the
background releases input, and physical clicks keep working normally unless an
armed recording or test expects a click with that finger count. Live Touch, Test
Lab, and the sequence builder start listening again on their own after you
resume KeyFlow or the trackpad becomes available again, as long as they are
visible in the frontmost Studio window; a few consecutive restarts without any
touch stop the retries. Switching
Studio tabs keeps an unsaved draft; closing the Studio window discards every
in-memory recording.

### Free-form paths

A learned free-form path is always independent of its position on the
trackpad. Its path-flexibility control can additionally ignore size,
orientation, or both. **Any angle (360°)** uses full-circle optimal path
alignment, so the same directional trace can match at every rotation.
Combining it with **Any size** matches the same shape elsewhere on the
trackpad, smaller or larger, and at any angle. Paths are compared in the
trackpad's real proportions, and the distance between a path and its template
is measured relative to the template's own size in every mode.

Each free-form path has its own **Minimum match score** from 50% to 99%,
available during creation and direct editing. The score is a normalized
geometric similarity between the completed path and its learned 32-point
template, computed after every finger has lifted; no score is claimed while
the path is incomplete. Lower scores accept broader variation. The time taken
to draw a path is not part of the match; timing still defines inherently
temporal families such as Tap and Hold.

### Editing, retesting, and re-teaching

Select a saved gesture in My Gestures to see its status, name and action,
recognition summary, and any conflicts. The switch beside its name turns it on
or off, and the toolbar holds **New Gesture**, **Test in Test Lab**,
**Duplicate**, and **Delete**. Name and action changes are saved with **Save**
and can be undone with **Revert** until then. **Edit…** in the Recognition
section opens the editor, which keeps the gesture's identity, action, and
ordering.

- Changing the name or the assigned action keeps the gesture qualified.
- Changing how it recognizes contacts (finger count, macOS coexistence, path
  flexibility, or match score) saves it as **Needs Retest**: it stays in the
  Library but does not run until it passes Test Lab again.
- Restoring taught size or orientation after that information was discarded
  requires **Re-teach from Examples**, which is available for single-stage
  gestures. Re-teaching keeps the old gesture active until the replacement
  examples pass replay and the replacement is saved.

**Test Lab** tries a saved gesture without running its action and reports the
release-time match and the saved threshold. A menu in its header switches
between gestures that can be tested, and **Test a Near Miss** checks that a
similar movement does not trigger it. For a gesture that needs a retest,
including gestures qualified by an earlier KeyFlow recognizer, it writes a new
qualification after an unbroken run of passing attempts: three intended
attempts for a single-stage gesture, and five intended plus three
not-intended attempts for a sequence. Requalifying an enabled gesture is not
blocked by conflicts it already had when Test Lab opened; a new conflict still
blocks it.

### Conflicts

Conflict analysis excludes the gesture being edited. Sequences are compared
stage by stage over the whole sequence: a sequence that begins with another
gesture is reported as a warning, because the shorter gesture is only held
back, not made indistinguishable. Every stage is also checked against KeyFlow's
fixed gestures and macOS gestures, with direction tolerance, so a diagonal
swipe whose accepted directions reach an axis is reported against a swipe on
that axis. Only an overlap that can be proved blocks saving; other cases are
non-blocking notes and are resolved at run time, where one physical gesture
runs at most one action. The creator checks directions and conflicts in the
recorded trackpad's physical proportions. Saved gestures do not record those
proportions, so the editor and the sequence builder assume a square surface:
on a wider trackpad they may report a conflict that cannot happen, but they
never miss one.

### Trackpad calibration

Trackpad Calibration tunes the thresholds of KeyFlow's fixed gestures to your
trackpad and hand. It can make swipes more responsive as well as more
deliberate. Start it from the **Calibration** page: choose Quick or Full, then
**Start Calibration** opens the guided Trackpad Calibration window.

- **Full** runs 22 controls: resting one to five fingers, three- to
  five-finger taps and clicks, four sweeps per axis, two diagonal controls,
  and a stillness control.
- **Quick** measures only the fixed gestures currently enabled: resting
  contacts and taps or clicks for their finger counts, four sweeps per enabled
  swipe axis plus two diagonal controls when a swipe gesture is enabled, and a
  stillness control.

Each step shows live contact count, elapsed time, maximum movement, recognizer
phase, attempt number, and retry guidance. Lifting too early during a resting,
click, or stillness step discards that touch, explains why, and restarts the
step's clock when the fingers land again. KeyFlow uses the trackpad only
while a step is capturing; analysis and review never hold input, so normal
gestures keep working while the window stays open. Sleep, locking the screen,
switching users, minimizing the window, or two minutes without the requested
contacts end the session.

The result is labelled **More responsive**, **More deliberate**,
**Mixed adjustments**, or **Defaults recommended**. Nothing changes until you
choose **Apply Calibration**; **Keep Current Settings** leaves the existing
thresholds in place. Removing a saved calibration is a separate, explicit
**Remove Calibration** choice. If one step reaches three attempts without a
usable sample, the session stops there and offers the same choices; nothing is
applied.

The Calibration page shows the calibration status and quality, recommends a
review after a macOS update, and offers **Reset Calibration to Defaults**.

The **Custom Gestures** page lists every saved gesture with its fingers,
behavior, and status (Ready, Off, Needs Retest, Draft, or Unavailable). Choosing
a gesture opens it in Gesture Studio, and **New Gesture** opens the creator.

Raw examples and calibration frames remain in bounded memory; only validated
gesture definitions or derived calibration thresholds are saved.

## Clicks on the trackpad

A physical click is consumed for a custom gesture only while that gesture is
waiting for it, and only when KeyFlow's view of the trackpad is current: if
touch frames are still queued or recognition is more than 50 ms behind, the
click goes to macOS unless a custom gesture has already won. If a consumed
click's gesture then fails without anything having acted, KeyFlow hands the
click back at its original location and click count, but only within 0.5
seconds, with the pointer within 4 points of where it was pressed, and with no
other keyboard or mouse input in between. Clicks consumed for fixed click
mappings or during calibration are never handed back.

## Menu bar and runtime controls

The menu-bar menu starts with a status line, such as **KeyFlow Is Active** or
**KeyFlow Is Paused** (with **Grant Accessibility Access…** when a permission is
missing), and can:

- pause or resume KeyFlow, stop recording a shortcut, or stop keeping the Mac
  awake;
- open KeyFlow, its Shortcuts or Gestures page, or Gesture Studio;
- check for updates, offer an available or installed update, and offer
  **What's New** after one;
- open Support, the Privacy Policy, or About KeyFlow.

Its icon is the style chosen in General, and switches to a pause symbol while
KeyFlow is paused. It keeps KeyFlow available when its Dock icon is hidden.

When **Launch KeyFlow at login** is enabled, application launch initializes the
saved configuration and input runtime directly from the application lifecycle.
The main KeyFlow window does not need to be opened for mappings to work. If
macOS has switched the login item off, the setting shows that it requires
approval in **System Settings › General › Login Items** and offers to open it.

KeyFlow restarts its keyboard and trackpad input after the Mac wakes, after a
trackpad is connected, and shortly after a missing permission is granted, and
checks input health periodically while it runs.

Every connected trackpad is used, including a built-in trackpad and a Magic
Trackpad together; a Magic Mouse is not. The trackpad a touch starts on owns
it until every finger lifts, and touches on another trackpad are ignored in
the meantime.

Only one copy of KeyFlow runs at a time. A second copy, including a
development build started while the installed app runs, says that KeyFlow is
already running, brings the running copy forward when it is the same app, and
quits. Relaunching to change Dock visibility waits for the previous copy to
exit.

### Safety

*New in 0.4.0.* With **Emergency pause** on (General, on by default), pressing
Escape five times within two seconds pauses every shortcut and gesture. Escape
still reaches your apps, and the pause is recorded in Activity. If KeyFlow
didn't finish starting on two launches in a row, the next launch starts paused
and Overview explains why, with **Resume**. *New in 0.3.0:* Overview says when
another app's Secure Input (a password field or Terminal's Secure Keyboard
Entry) hides key presses from shortcuts.

Configuration problems and recovery notices raised while the Gesture Studio or
Trackpad Calibration window is frontmost are shown in that
window as an alert, with **Open KeyFlow Window** where the main window offers
more options. The banner at the top of the main window remains as well.

## Software updates

*New in 0.2.0.* KeyFlow updates itself from GitHub Releases, so a
new version does not need a manual download. **Check for Updates…** in the
menu-bar menu or the **Updates** page looks right away; the Software Update
window shows the new version and its release notes with **Install and
Relaunch**, **Remind Me Later**, and **Skip This Version**.

The Updates page chooses what happens when a scheduled daily check finds a
release:

- **Don't check automatically** — only Check for Updates contacts GitHub.
- **Check daily and ask before installing** (default) — the window appears
  without taking focus from the app you are using; nothing is downloaded until
  you choose Install.
- **Download automatically, ask to relaunch** — the update is downloaded and
  verified in the background, then KeyFlow asks to relaunch.
- **Install updates automatically** — the update is downloaded, verified, and
  installed in the background; the new version starts the next time KeyFlow
  launches, or now if you choose **Relaunch to Finish Updating** in the menu.

*New in 0.7.0.* **Update channel** chooses **Stable** or **Beta**. Beta builds
bring new features first and may have rough edges; beta copies also receive
every stable release, and switching back to Stable never installs an older
build.

*New in 0.7.0.* The first time a newer build runs, Overview shows **Updated to
KeyFlow** with the version, and the menu-bar menu gains **What's New in
KeyFlow**. Both open that version's release notes in a window and stay until
you open the notes or choose **Dismiss**; nothing opens by itself. A new
installation shows the welcome guide instead. **What's New** on the About page
opens the notes at any time. They are part of the app, so no network is used.

Before installing, KeyFlow verifies the release's Ed25519 signature, the
download's SHA-256 checksum, and that the new app is signed by the same
developer as the installed one, then swaps the two apps atomically. Settings,
macOS permissions, and launch at login carry over; the replaced version is kept
in `~/Library/Application Support/KeyFlow/Updates/Previous`. KeyFlow updates
itself only from a folder you can write to, such as Applications; otherwise it
explains how to update manually. See the [update policy](UPDATE_POLICY.md).

## Persistence and diagnostics

- Configuration uses migratable JSON with atomic writes. Rapid edits, such as
  dragging a slider, are combined and written about 0.75 seconds later; pending
  changes are written before KeyFlow quits or relaunches.
- Writes take a lock and check the stored revision, so two running copies of
  KeyFlow cannot overwrite each other's changes.
- Up to ten routine backups (at most one per minute while you edit, plus one
  for the first change after each launch) and the three most recent
  pre-migration copies support recovery.
- If the configuration file is damaged or missing, KeyFlow restores the newest
  usable backup and shows a notice. A damaged file is renamed
  `configuration.corrupt-<UTC time>.json`, never deleted.
- If the configuration cannot be loaded or recovered, KeyFlow keeps running in
  read-only mode and offers **Retry**, **Restore Newest Backup**, and
  **Reset to Defaults…** at the top of its window. Restoring or resetting keeps
  the previous file as `configuration.replaced-<UTC time>.json` or
  `configuration.reset-<UTC time>.json`.
- Stored items this version cannot use (for example a gesture saved by a newer
  build) are kept unchanged and inactive.
- *New in 0.4.0.* **Backups and Transfer** (under KeyFlow) exports chosen
  sections (Keyboard Shortcuts, Gestures and Custom Gestures, Window Switcher,
  General Preferences) to a JSON file. Calibration and the custom screenshot
  folder stay on the Mac. Importing previews every item as **New**, **Same
  Keys**, **Already Here**, or **Can't Import** before anything changes.
  **Merge** adds new items turned off (custom gestures then need a Test Lab
  pass on this Mac); **Replace** swaps the exported sections. KeyFlow backs up
  the current settings first, and flags apps or files opened by path that may
  not exist on this Mac.
- The same page lists every backup and set-aside file with its date and
  contents, and can restore one (the current settings are set aside first),
  show it in Finder, or move a set-aside file to the Trash.
- Activity is bounded and held in memory.
- Diagnostics exports omit typed text, mapping names, triggers, action values,
  screenshots, and window content.

## Experimental capability

Raw multi-finger recognition relies on an undocumented macOS framework behind
an isolated compatibility bridge. It can be unavailable after a macOS update
and must never prevent keyboard shortcuts or normal pointer input from working.

Read [Multitouch compatibility](MULTITOUCH_COMPATIBILITY.md) for the exact
support policy.
