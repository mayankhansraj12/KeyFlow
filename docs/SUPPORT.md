# Support

## Supported release

Latest published release: KeyFlow `0.6.0`, an open-source macOS release that
updates itself from GitHub Releases. Community support covers installation, permissions,
keyboard shortcuts and their actions, fixed gesture features, the Sound Bar, screenshot
behavior, the window switcher, configuration recovery, and privacy-redacted
diagnostics on macOS 15 or later.

Builds from source are development builds. Bug reports about them are
welcome; say that you built from source and include the commit.

Raw multitouch is experimental until the physical matrix is complete.
The in-app updater starts with 0.2.0; 0.1.7 is updated once by downloading the
new release. Mac App Store distribution, arbitrary scripts, and a wider
BetterTouchTool-scale feature set are outside this release's support boundary.

### Moving to another Mac, or going back

Open **Backups and Transfer** under KeyFlow. **Export…** writes the sections you
choose to a file; on the other Mac, **Choose File…** previews the import, and
**Merge** adds new items turned off so you can check each one. To go back to
earlier settings, pick a backup in the list and choose **Restore…**; your
current settings are set aside next to the configuration first.

### A shortcut works in one app but not another

Open the shortcut and check **Works in**. Then use **Why Didn't My Shortcut
Run?** in Activity: switch to the app, come back, and press the shortcut there
to see which rule KeyFlow would use. Apps listed under **Pause in These Apps**
in General pause KeyFlow entirely.

### Caps Lock does nothing

With Hyper Key on, Caps Lock is ✦ instead of switching letter case; turn it off
on the Hyper Key page to get Caps Lock back. If KeyFlow crashed with Hyper Key
on, relaunch KeyFlow or log out. As a last resort, run
`hidutil property --set '{"UserKeyMapping":[]}'` in Terminal, which clears every
key remapping, including ones from other apps.

### A modifier tap doesn't run, or runs when I don't expect it

A tap must be quick (a quarter of a second at most), of the chosen left or right
key, with nothing else held, clicked, or scrolled. Taps don't work while Secure
Input is on, for example in a password field. With Sticky Keys on, a tap both
latches the modifier for the next key and runs the shortcut; use a double tap or
shortcut keys instead, or turn Sticky Keys off in **System Settings →
Accessibility → Keyboard**.

### Shortcuts stopped responding

If you pressed Escape five times quickly, KeyFlow paused itself: choose
**Resume** in the menu bar or on Overview. While a password field or Terminal's
Secure Keyboard Entry is active, macOS hides key presses from every app like
KeyFlow; Overview says so, and shortcuts work again once it turns off.

## Requesting help

Use [GitHub Issues](https://github.com/mayankhansraj12/KeyFlow/issues) for
non-sensitive, reproducible bugs and focused feature proposals. Include:

- KeyFlow version/build (and the commit, for a source build) and macOS version;
- Mac/trackpad class without serial numbers;
- exact steps and expected/observed behavior;
- the redacted diagnostics report from **About › Export Diagnostics…** when
  useful.

Do not post configuration files, typed text, action values, screenshots
containing private content, signing material, or security vulnerabilities in a
public issue. Report vulnerabilities through
[GitHub private vulnerability reporting](https://github.com/mayankhansraj12/KeyFlow/security/advisories/new).

This is a community-maintained release and has no guaranteed response time.
