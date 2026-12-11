#!/bin/zsh

# Launches a packaged KeyFlow.app for three seconds with an isolated home and
# fails on an early exit or a fatal startup diagnostic. CI runs it after the
# ad-hoc bundle is built.
#
# Isolation: a non-sandboxed app resolves ~/Library through the user database,
# not $HOME, so HOME alone would still reach the real
# ~/Library/Application Support/KeyFlow. CFFIXED_USER_HOME redirects Foundation's
# home and search-path lookups (Application Support, Preferences) to the
# temporary directory. As a tripwire, the script also fails if the real
# configuration file appears or changes while the app is running.

set -euo pipefail

ROOT="${0:A:h:h}"
APP_DIR="${1:-$ROOT/dist/KeyFlow.app}"
EXECUTABLE="$APP_DIR/Contents/MacOS/KeyFlowApp"
TEMP_HOME="$(mktemp -d)"
TEMP_HOME="${TEMP_HOME:A}"
LOG_FILE="$TEMP_HOME/keyflow-smoke.log"
REAL_CONFIGURATION="$(dscl . -read "/Users/$(id -un)" NFSHomeDirectory 2>/dev/null | awk '{ print $2 }')"
REAL_CONFIGURATION="${REAL_CONFIGURATION:-$HOME}/Library/Application Support/KeyFlow/configuration.json"
PID=""

function cleanup() {
    if [[ -n "$PID" ]] && kill -0 "$PID" 2>/dev/null; then
        kill -TERM "$PID" 2>/dev/null || true
        for _ in {1..20}; do
            kill -0 "$PID" 2>/dev/null || break
            sleep 0.1
        done
        kill -KILL "$PID" 2>/dev/null || true
    fi
    rm -rf "$TEMP_HOME"
}
trap cleanup EXIT INT TERM

function configuration_fingerprint() {
    if [[ -e "$REAL_CONFIGURATION" ]]; then
        stat -f '%m:%z:%i' "$REAL_CONFIGURATION"
    else
        print absent
    fi
}

[[ -x "$EXECUTABLE" ]] || { print -u2 "Missing packaged executable: $EXECUTABLE"; exit 1; }
mkdir -p "$TEMP_HOME/Library/Application Support" "$TEMP_HOME/Library/Preferences"
REAL_CONFIGURATION_BEFORE="$(configuration_fingerprint)"

HOME="$TEMP_HOME" \
CFFIXED_USER_HOME="$TEMP_HOME" \
KEYFLOW_DISABLE_RAW_MULTITOUCH=1 \
KEYFLOW_DISABLE_UPDATES=1 \
KEYFLOW_PERFORMANCE_SIGNPOSTS=0 \
    "$EXECUTABLE" >"$LOG_FILE" 2>&1 &
PID=$!

for _ in {1..30}; do
    if ! kill -0 "$PID" 2>/dev/null; then
        print -u2 "Packaged app exited during smoke startup"
        sed -n '1,160p' "$LOG_FILE" >&2
        exit 1
    fi
    sleep 0.1
done

if grep -Ei "fatal error|abort trap|segmentation fault|dyld.*(missing|not loaded)" "$LOG_FILE"; then
    print -u2 "Packaged app emitted a fatal startup diagnostic"
    exit 1
fi

if [[ "$(configuration_fingerprint)" != "$REAL_CONFIGURATION_BEFORE" ]]; then
    print -u2 "Home isolation failed: the real configuration changed during the smoke launch: $REAL_CONFIGURATION"
    exit 1
fi

print "Packaged app remained healthy through isolated-home startup"
