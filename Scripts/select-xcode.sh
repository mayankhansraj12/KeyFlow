#!/bin/zsh

# Selects an explicit, full Xcode for CI and release jobs.
#
# KeyFlow cannot build with the Command Line Tools package alone: the SwiftUI
# and swift-testing macro plug-ins ship only inside Xcode. A runner image can
# also change its default Xcode at any time, so jobs select one explicitly.
#
# The newest non-beta Xcode matching KEYFLOW_XCODE_GLOB (default
# /Applications/Xcode_26*.app, the GitHub-hosted runner naming scheme) is
# selected through DEVELOPER_DIR. In GitHub Actions the choice is exported to
# later steps through GITHUB_ENV, and `version` is written to GITHUB_OUTPUT
# for cache keys. No sudo or global `xcode-select` change is needed.

set -euo pipefail

PATTERN="${KEYFLOW_XCODE_GLOB:-/Applications/Xcode_26*.app}"

candidates=(${~PATTERN}(N/))
candidates=(${candidates:#*[Bb]eta*})
if (( ${#candidates} == 0 )); then
    print -u2 "No non-beta Xcode matching '$PATTERN' is installed."
    print -u2 "Install Xcode 26 or later, or set KEYFLOW_XCODE_GLOB to an installed Xcode path."
    installed=(/Applications/Xcode*.app(N/))
    print -u2 "Installed Xcode bundles: ${(j:, :)${installed:-(none)}}"
    exit 1
fi

SELECTED="$(print -l -- "${candidates[@]}" | sort -V | tail -n 1)"
DEVELOPER_DIR="$SELECTED/Contents/Developer"
[[ -x "$DEVELOPER_DIR/usr/bin/xcodebuild" ]] || {
    print -u2 "Selected Xcode is incomplete: $DEVELOPER_DIR/usr/bin/xcodebuild is missing"
    exit 1
}
export DEVELOPER_DIR

XCODE_VERSION="$(xcodebuild -version | tr '\n' ' ' | sed -E 's/[[:space:]]+$//')"
print "Selected $SELECTED"
xcodebuild -version
swift --version

if [[ -n "${GITHUB_ENV:-}" ]]; then
    print -r -- "DEVELOPER_DIR=$DEVELOPER_DIR" >> "$GITHUB_ENV"
fi
if [[ -n "${GITHUB_OUTPUT:-}" ]]; then
    print -r -- "version=${XCODE_VERSION// /-}" >> "$GITHUB_OUTPUT"
fi
