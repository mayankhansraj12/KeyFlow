# Building and releasing KeyFlow

## Requirements

- macOS 15 or later
- **Xcode 26 or later.** The Command Line Tools package alone is not enough:
  SwiftUI's `@State`/`@Observable` macros and swift-testing's `#expect`
  are implemented by compiler plug-ins that ship only inside Xcode. With the
  Command Line Tools selected, the app fails to compile (`SwiftUIMacros` not
  found) and the tests fail (`TestingMacros` not found).

Check which developer directory is active:

```sh
xcode-select -p        # should end in Xcode.app/Contents/Developer
xcodebuild -version    # should report Xcode 26 or later
```

Select Xcode for every command:

```sh
sudo xcode-select --switch /Applications/Xcode.app/Contents/Developer
```

or for a single command, without changing the system default:

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer ./Scripts/validate.sh
```

CI and release jobs never rely on the runner's default: `Scripts/select-xcode.sh`
selects the newest non-beta `/Applications/Xcode_26*.app` through
`DEVELOPER_DIR`, prints `xcodebuild -version`, and fails if none is installed.
Set `KEYFLOW_XCODE_GLOB` to select another installed Xcode.

## Validate the repository

```sh
./Scripts/validate.sh
```

This runs the architecture, documentation, and test-quality audits, the strict
formatter check, the complete test suite, a warnings-as-errors release build,
script and property-list linting, and the production metadata audit.

### Tests

- `./Scripts/test.sh all` runs every test.
- `./Scripts/test.sh functional` skips the wall-clock budgets (tests whose
  names start with `performanceBudget`). It runs in two passes: every suite
  except the SwiftUI render suites (types named `…RenderTests`) in parallel,
  then the render suites serially, because laying views out on the main
  thread can starve the timers other tests wait on. `parallel` and `render`
  run one pass each. Sanitizer and coverage runs use these modes.
- `./Scripts/test.sh performance` runs only the wall-clock budgets.
- `./Scripts/validate.sh` runs the functional tests in parallel, then the
  wall-clock budgets serially, so other tests cannot distort their timing.

Test totals change with almost every pull request, so the documentation does
not record them. To count:

```sh
python3 Scripts/audit-tests.py                 # number of @Test functions
swift test list | wc -l                        # enumerated test cases
swift test list | grep -c performanceBudget    # wall-clock budget tests
```

`swift test list` expands parameterized tests, so its count can exceed the
number of `@Test` functions.

Wall-clock budget tests that are sensitive to machine load split their work
into several short runs and compare the fastest run with the budget (see
`fastestWallClockRun` in the core tests), so a busy machine slows some runs
without failing the test, while a real regression slows all of them.

### Coverage

```sh
./Scripts/coverage.sh
```

CI enforces two line-coverage floors: **60%** for everything under `Sources/`
and **87%** for `Sources/KeyFlowCore/`. They are measured as follows:

1. `Scripts/test.sh parallel` and then `Scripts/test.sh render`, each with
   `--enable-code-coverage`, run the functional suite's two passes with
   instrumentation, and `llvm-profdata merge` combines their profiles.
   Wall-clock budgets are excluded because instrumentation distorts timing.
2. Every XCTest bundle under `swift build --show-bin-path` is passed to
   `llvm-cov` (`KeyFlowPackageTests.xctest` on toolchains that produce a
   combined bundle, otherwise every per-target `*Tests.xctest`), together with
   the merged profile of both passes.
3. `llvm-cov export -summary-only` reports executable-line coverage per file.
   The script sums covered and executable lines over files whose path,
   relative to the repository root, starts with `Sources/` (all targets,
   including the two C bridges) and, separately, `Sources/KeyFlowCore/`.
   Tests and generated files under `.build` are not counted.

The per-file report is written to `.build/coverage-report.txt`; CI uploads it
as the `KeyFlow-coverage-<commit>` artifact. `KEYFLOW_MIN_SOURCE_LINE_COVERAGE`
and `KEYFLOW_MIN_CORE_LINE_COVERAGE` override the floors for local experiments
only; CI always uses the defaults. The floors leave little headroom, so a pull
request that removes tested code or adds untested platform code should add
tests rather than lower a floor. Lowering a floor requires a reviewed change to
`Scripts/coverage.sh` and this section.

## Build the application

```sh
./Scripts/build-app.sh
open dist/KeyFlow.app
```

When `CODE_SIGN_IDENTITY` is not supplied, the script creates an isolated,
stable, self-signed local identity under the ignored `.local-signing`
directory. A stable identity prevents unnecessary Accessibility and Input
Monitoring resets between local rebuilds.

Use another installed identity when required:

```sh
CODE_SIGN_IDENTITY="Apple Development: Example (TEAMID)" \
  ./Scripts/build-app.sh
```

The bundle version comes from `Resources/Info.plist`. While the source version
is unreleased (see the [changelog](../CHANGELOG.md)), local builds carry that
development version, so they are never confused with a published download.
The script also bundles `docs/RELEASE_NOTES_<version>.md` for that version as
`Contents/Resources/ReleaseNotes.md`, which What's New shows after an update,
and stops if the file is missing or empty; `Scripts/verify-app.sh` checks the
result. An app started with `swift run` has no bundled notes, so What's New
stays hidden there.

### Smoke-launch a packaged app

```sh
./Scripts/smoke-packaged-app.sh [path/to/KeyFlow.app]
```

The script launches the bundle for three seconds with raw multitouch disabled
and `HOME` and `CFFIXED_USER_HOME` pointing at a temporary directory, so the
app reads and writes `Library/Application Support/KeyFlow` and its preferences
there instead of in your account. It fails on an early exit, a fatal startup
diagnostic, or any change to your real configuration file. CI runs it on the
ad-hoc-signed universal bundle.

## Build the universal DMG

```sh
./Scripts/build-local-dmg.sh
open release/KeyFlow-*.dmg
```

The DMG is written to `release/KeyFlow-<version>.dmg`, where `<version>` is
`CFBundleShortVersionString` in `Resources/Info.plist`. The pipeline:

1. builds arm64 and x86_64 release executables;
2. combines them into a universal binary;
3. assembles and locally signs `KeyFlow.app`;
4. renders a non-alpha, 144-DPI Retina installer background;
5. writes deterministic Finder metadata for the background and icon positions;
6. creates a compressed drag-to-Applications DMG;
7. remounts and verifies the app, architecture, layout, and artwork metadata.

On its first run, the DMG script installs the hash-pinned packages listed in
`Scripts/dmg-requirements.txt` into `.build/dmg-python`. These packages are
build-time tools and are not shipped inside KeyFlow.

An optional first argument selects another output path:

```sh
./Scripts/build-local-dmg.sh release/KeyFlow-custom.dmg
```

## Credentialed release pipeline

Public binaries are signed with Hardened Runtime in one of two modes, chosen
with `KEYFLOW_SIGNING_MODE`:

- **`self-signed`** — the `KeyFlow Local Development` release certificate from
  `Scripts/setup-local-signing.sh`. Not notarized, so the first manual install
  needs **Open Anyway**; later versions arrive through the in-app updater. The
  app's designated requirement must equal `SelfSignedDesignatedRequirement` in
  `Resources/ReleasePolicy.plist`, or the release stops: installed copies
  would reject it and lose their permissions.
- **`developer-id`** (default) — a Developer ID Application certificate,
  notarized and stapled.

Every release also writes `KeyFlow-update.json`, the Ed25519-signed manifest
the in-app updater reads (see the [update policy](UPDATE_POLICY.md)). Create
the signing key once with `./Scripts/setup-update-signing.sh`, which keeps it
in `.local-signing/update-signing-key` and adds its public key to
`Resources/Info.plist`; back the key up.

`Scripts/release.sh` has two phases:

| Phase | Needs credentials | Does |
|---|---|---|
| `release.sh build` | No | release preflight, `validate.sh`, universal executable |
| `release.sh sign [executable]` | Yes | app bundle, signing (and notarization for Developer ID), DMG, ZIP, `KeyFlow-update.json`, `SHA256SUMS` |
| `release.sh` | Yes | both phases in order |

Local self-signed release from the maintainer Mac that holds the certificate:

```sh
KEYFLOW_SIGNING_MODE=self-signed \
CODE_SIGN_KEYCHAIN="$(./Scripts/setup-local-signing.sh)" \
KEYFLOW_UPDATE_SIGNING_KEY_FILE=.local-signing/update-signing-key \
  ./Scripts/release.sh
```

Local Developer ID release:

```sh
./Scripts/store-notarization-credentials.sh \
  "KeyFlow Notarization" "APPLE_ID_EMAIL" "TEAM_ID"

DEVELOPER_ID_APPLICATION="Developer ID Application: Example Developer (TEAM_ID)" \
DEVELOPER_TEAM_ID="TEAM_ID" \
NOTARY_PROFILE="KeyFlow Notarization" \
KEYFLOW_UPDATE_SIGNING_KEY_FILE=.local-signing/update-signing-key \
  ./Scripts/release.sh
```

`CODE_SIGN_KEYCHAIN` and `NOTARY_KEYCHAIN` name a specific keychain when the
identity or notary profile is not in the default search list.

The GitHub Release workflow runs the `build` phase in a job without secrets,
then the `sign` phase in the protected `production` environment on the
verified executable, and publishes from a third job, marking the release
Latest so installed copies find its `KeyFlow-update.json`. It starts by itself
once CI passes on a `main` commit that carries the signed version tag, and can
also be run by hand. Store the
self-signed release secrets once with `./Scripts/store-release-secrets.sh`. See
[GitHub production controls](GITHUB_PRODUCTION_CONTROLS.md).

### Signed release tags

`Scripts/release-preflight.sh` requires an annotated `v<version>` tag on the
pushed `main` commit, signed in one of two ways:

- **SSH (recommended):** add the public key you sign with to
  [`.github/allowed_signers`](../.github/allowed_signers) through a reviewed
  pull request, then create the tag with `gpg.format=ssh`:

  ```sh
  git -c gpg.format=ssh -c user.signingkey="$HOME/.ssh/id_ed25519.pub" \
    tag -s v<version> -m "KeyFlow <version>"
  ```

  The preflight verifies the tag only against that file and fails with
  "add your signing key to .github/allowed_signers" while it lists no key.
- **OpenPGP:** sign with `git tag -s` using a GPG key. The preflight verifies
  against the local keyring; the release workflow imports only the public key
  stored in the `RELEASE_TAG_GPG_PUBLIC_KEY` repository variable.

Before tagging, change the changelog heading from `Unreleased — <version>` to
`<version> — <date>` and remove "Unreleased" from the title of
`docs/RELEASE_NOTES_<version>.md`; the preflight rejects either marker.

Credentials belong in the macOS keychain or protected CI secrets. Never commit
certificates, private keys, app-specific passwords, API keys, notarization
responses containing sensitive context, or generated signing keychains.

Before publishing, complete the [release checklist](RELEASE_CHECKLIST.md).

## Maintenance tools

These scripts are run by hand when the artwork changes; CI does not run them.

- `Scripts/render-dmg-background.swift` is invoked by `build-local-dmg.sh`.
- `Scripts/render-github-social-preview.swift` renders the repository social
  preview image from the app icon. Regenerate it after changing the icon, then
  upload it under **Settings → General → Social preview**:

  ```sh
  swift Scripts/render-github-social-preview.swift \
    Resources/AppIconMaster.png docs/assets/github-social-preview.png
  ```
