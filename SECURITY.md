# Security policy

KeyFlow processes global input and interacts with macOS Accessibility,
ScreenCaptureKit, and event-synthesis APIs. Input capture, configuration
parsing, native compatibility bridges, diagnostics, and release signing are
treated as security-sensitive boundaries.

## Supported versions

| Version | Security updates |
|---|---|
| Current `main` branch and latest published release | Supported on a best-effort basis |
| Older commits, unofficial binaries, and forks | Not supported |

Security fixes target the latest published release and the current `main`
branch.

## Report a vulnerability

Please use
[GitHub private vulnerability reporting](https://github.com/mayankhansraj12/KeyFlow/security/advisories/new).

Do not include sensitive reproduction material in a public issue. In
particular, do not publish configuration files, typed text, action values,
window screenshots, diagnostic exports containing private context, or signing
material.

Include only what is needed to reproduce the issue:

- affected KeyFlow and macOS versions;
- impact and prerequisites;
- minimal reproduction steps;
- whether the problem affects input suppression, event synthesis, permissions,
  configuration, diagnostics, or a native bridge.

The maintainers will acknowledge the report, assess affected versions, and
coordinate remediation and disclosure through the private advisory.

## Security boundaries

- KeyFlow never logs typed text, keyboard shortcut contents, action values,
  mapping names, raw trackpad frames, contact coordinates or gesture movement,
  screenshots, or window content. Error descriptions (which can name
  applications, files, or folders) and file paths are logged only with the
  `private` log privacy level, so macOS redacts them unless private-data
  logging is enabled on the Mac. Counts, status codes, and process
  identifiers are logged in readable form. See
  [What KeyFlow logs](docs/PRIVACY.md#what-keyflow-logs).
- Release credentials belong only in the macOS keychain or protected CI
  secrets. The release workflow validates and builds in a job without
  secrets, signs in a separate job that deletes the imported key files
  immediately, and accepts only release tags signed by a key listed in
  `.github/allowed_signers` (or the published OpenPGP release key).
- The in-app updater installs only releases whose manifest is signed by a key
  listed in the app's `KeyFlowUpdatePublicKeys`, whose download matches the
  signed SHA-256, and whose app satisfies the installed copy's designated
  requirement. It uses HTTPS only and sends no user data. Report a way to make
  it install anything else as a vulnerability. See the
  [update policy](docs/UPDATE_POLICY.md).
- Raw multitouch uses an isolated compatibility bridge around an undocumented
  Apple framework and must fail open when unavailable.
- Generated signing identities, credentials, build products, diagnostics, and
  local automation state are excluded from version control.

Ignore rules reduce accidental exposure, but contributors must still review
their staged changes and use secret scanning.
