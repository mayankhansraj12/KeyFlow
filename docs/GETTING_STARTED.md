# Getting started with KeyFlow

## Requirements

- macOS 15 or later
- A built-in trackpad or Magic Trackpad for gesture features (both can be used together in 0.2.0)

Keyboard shortcuts do not require a trackpad. Window previews require the
optional Screen Recording permission.

## Install from a DMG

1. Download the DMG from
   [the latest published release](https://github.com/mayankhansraj12/KeyFlow/releases/latest)
   (currently KeyFlow 0.2.0, also available directly as
   [KeyFlow-0.2.0.dmg](https://github.com/mayankhansraj12/KeyFlow/releases/download/v0.2.0/KeyFlow-0.2.0.dmg)).
2. Open the DMG.
3. Drag **KeyFlow** into **Applications**.
4. Eject the KeyFlow installer.
5. Open KeyFlow from Applications.

Starting with 0.2.0, KeyFlow updates itself: keep it in **Applications** and
it offers new versions from its menu and its **Updates** page, so this download
is needed only once.

KeyFlow is signed but not Apple-notarized. If macOS blocks the
first launch, Control-click KeyFlow, choose **Open**, and confirm. You can also
use **System Settings → Privacy & Security → Open Anyway**.

## First launch

A new installation opens with a short welcome guide: what KeyFlow does, the
permissions it needs (you can grant them now or later), and switches for the
volume gesture, the Window Switcher, and launch at login. Choose **Done**, or
**Add a Shortcut** to create your first shortcut right away. Reopen the guide
anytime from **About › Show Welcome Guide**. Upgrading from an earlier version
does not show it.

## Grant permissions

Open KeyFlow's **Permissions** page in the sidebar.

Choose **Grant Access…** for a permission. macOS shows its prompt the first
time; if no prompt appears, choose **Grant Access…** again to open System
Settings, enable KeyFlow in the requested list, then return to KeyFlow and
choose **Refresh Status** in the toolbar. KeyFlow also retries its input shortly
after a missing permission is granted.

### Accessibility

Keyboard shortcuts run through Accessibility. It also lets KeyFlow post
synthetic keyboard events and raise a window selected through the switcher.

### Input Monitoring

Grant Input Monitoring too if KeyFlow reports that macOS still blocks global
input. Enable the exact KeyFlow application installed in Applications, and
relaunch if macOS asks you to.

### Screen Recording

Screen Recording is optional. It adds live window thumbnails to the interactive
switcher, and it is needed to save an additional screenshot copy when macOS
sends screenshots to Clipboard, Preview, Mail, or Messages. Without it, KeyFlow
continues to show application icons and window titles, and screenshots still
work without the extra copy.

## Create an app shortcut

1. Open **Shortcuts**.
2. Choose **Add Shortcut** (the + button in the toolbar). The new shortcut opens
   in the list, ready to edit.
3. Choose **Choose App…** and select the application to open.
4. Click the **Shortcut** control and press a keyboard chord. It must include
   ⌘, ⌃, or ⌥; only F1–F20 may be used on their own. Recording stops after 15
   seconds or when KeyFlow is no longer the active app.
5. Turn the shortcut on with its switch and try it outside KeyFlow.

Each shortcut shows its app, keys, and status (On, Off, Set Up, or Conflict).
Click a shortcut to show or hide its settings. **Reserve for KeyFlow** keeps the
active app from also receiving the shortcut.

## Configure gestures

Open **Gestures** and enable only the features you want. Each discrete trigger
can belong to one feature at a time; unavailable triggers identify the feature
already using them.

- Volume uses a continuous four- or five-finger vertical gesture.
- Mute / Unmute and Play / Pause use a multi-finger tap or physical click.
- Screenshot and Custom Screenshot use a multi-finger tap or physical click.

The interactive four-finger window switcher is turned on and customized
separately in **Window Switcher**. **Restore Defaults** in its toolbar resets
its layout and appearance after you confirm.

Gesture Studio, custom gestures, and trackpad calibration are new in KeyFlow
0.2.0, which is not yet published. They are available only when you
[build from source](BUILDING.md); see the [feature guide](FEATURES.md).

## Safety and recovery

- Use the menu-bar item to pause all mappings.
- If a shortcut behaves unexpectedly, pause KeyFlow before editing it.
- If a permission appears enabled in System Settings but disabled in KeyFlow,
  remove the stale KeyFlow entry, add the copy in Applications again, relaunch,
  and refresh.
- Configuration backups are stored beside the active configuration under
  `~/Library/Application Support/KeyFlow`.
- If the configuration file is damaged, KeyFlow restores the newest usable
  backup, tells you, and keeps the damaged file as
  `configuration.corrupt-<UTC time>.json`.
- If KeyFlow cannot load its configuration, it keeps running without saving
  changes and shows a banner with **Retry**, **Restore Newest Backup**, and
  **Reset to Defaults…**. Restoring or resetting keeps the previous file
  beside the new one.

For unresolved problems, read [Support](SUPPORT.md) before opening an issue.
