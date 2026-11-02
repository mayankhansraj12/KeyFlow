#!/bin/zsh

# Enforces the line-coverage floors documented in docs/BUILDING.md.
#
# The functional suite runs with coverage instrumentation; wall-clock
# performance budgets are excluded because instrumentation distorts timing.
# Every XCTest bundle produced by the active toolchain is passed to llvm-cov:
# older SwiftPM layouts emit one KeyFlowPackageTests.xctest, while newer ones
# emit one <Target>Tests.xctest bundle per test target.
#
# Extra arguments are forwarded to `swift test` for local diagnosis only (for
# example `--filter`); CI runs this script without arguments.

set -euo pipefail

ROOT="${0:A:h:h}"
MIN_SOURCE_COVERAGE="${KEYFLOW_MIN_SOURCE_LINE_COVERAGE:-60}"
MIN_CORE_COVERAGE="${KEYFLOW_MIN_CORE_LINE_COVERAGE:-87}"
SUMMARY="$(mktemp)"
trap 'rm -f "$SUMMARY"' EXIT

function fail() {
    print -u2 "Coverage failed: $1"
    exit 1
}

command -v jq >/dev/null || fail "jq is required"

cd "$ROOT"
Scripts/test.sh functional --enable-code-coverage "$@"

BIN_DIR="$(swift build --show-bin-path)"
CODECOV_DIR="$(swift test --show-codecov-path)"
CODECOV_DIR="${CODECOV_DIR:h}"
REPORT="$ROOT/.build/coverage-report.txt"

PROFILE="$CODECOV_DIR/default.profdata"
if [[ ! -f "$PROFILE" ]]; then
    profiles=("$CODECOV_DIR"/*.profdata(N))
    (( ${#profiles} == 1 )) || fail "expected one merged coverage profile in $CODECOV_DIR, found ${#profiles}"
    PROFILE="${profiles[1]}"
fi

# Prefer the combined bundle when the toolchain produced one; otherwise use
# every per-target bundle. Mixing both would double-count the same code.
bundles=("$BIN_DIR"/KeyFlowPackageTests.xctest(N/))
if (( ${#bundles} == 0 )); then
    bundles=("$BIN_DIR"/*.xctest(N/))
fi
(( ${#bundles} > 0 )) || fail "no XCTest bundles were found in $BIN_DIR"

TEST_BINARIES=()
for bundle in "${bundles[@]}"; do
    binary="$bundle/Contents/MacOS/${${bundle:t}%.xctest}"
    [[ -x "$binary" ]] || fail "test bundle has no executable: $binary"
    TEST_BINARIES+=("$binary")
done

OBJECT_ARGUMENTS=("${TEST_BINARIES[1]}")
for binary in "${TEST_BINARIES[@]:1}"; do
    OBJECT_ARGUMENTS+=(-object "$binary")
done

print "Coverage objects: ${(j:, :)${TEST_BINARIES[@]:t}}"
xcrun llvm-cov export "${OBJECT_ARGUMENTS[@]}" -instr-profile "$PROFILE" -summary-only > "$SUMMARY"
xcrun llvm-cov report "${OBJECT_ARGUMENTS[@]}" \
    -instr-profile "$PROFILE" \
    -ignore-filename-regex='(Tests/|\.build/)' > "$REPORT"

# Line coverage is summed over every file under Sources/ (Swift and the two C
# bridges) and, separately, over Sources/KeyFlowCore/. Paths are matched
# relative to the repository root so a checkout directory that happens to be
# named "Sources" cannot pull tests or generated files into the total. llvm-cov
# merges identical functions across objects; grouping by file name keeps a file
# from being counted twice if a toolchain reports it once per object.
function line_coverage() {
    local prefix="$1"
    jq -r --arg root "$ROOT/" --arg prefix "$prefix" '
        [.data[].files[]
            | (.filename | if startswith($root) then .[($root | length):] else . end) as $relative
            | select($relative | startswith($prefix))
            | {filename: $relative, lines: .summary.lines}]
        | group_by(.filename)
        | map(max_by(.lines.covered))
        | reduce .[] as $item ({files: 0, count: 0, covered: 0};
            .files += 1 | .count += $item.lines.count | .covered += $item.lines.covered)
        | if .count == 0 then "none" else "\(.covered * 100 / .count) \(.files)" end
    ' "$SUMMARY"
}

SOURCE_RESULT="$(line_coverage "Sources/")"
CORE_RESULT="$(line_coverage "Sources/KeyFlowCore/")"
[[ "$SOURCE_RESULT" != none ]] || fail "no files under $ROOT/Sources were found in the coverage export"
[[ "$CORE_RESULT" != none ]] || fail "no files under $ROOT/Sources/KeyFlowCore were found in the coverage export"
SOURCE_COVERAGE="${SOURCE_RESULT%% *}"
CORE_COVERAGE="${CORE_RESULT%% *}"
print "Measured files: Sources ${SOURCE_RESULT##* }, KeyFlowCore ${CORE_RESULT##* }"

function require_coverage() {
    local actual="$1"
    local minimum="$2"
    local label="$3"
    awk -v actual="$actual" -v minimum="$minimum" 'BEGIN { exit(actual + 0 >= minimum + 0 ? 0 : 1) }' \
        || fail "$label line coverage ${actual}% is below ${minimum}%"
}

require_coverage "$SOURCE_COVERAGE" "$MIN_SOURCE_COVERAGE" "Source"
require_coverage "$CORE_COVERAGE" "$MIN_CORE_COVERAGE" "KeyFlowCore"

printf 'Coverage passed: source %.2f%% (minimum %.2f%%), KeyFlowCore %.2f%% (minimum %.2f%%)\n' \
    "$SOURCE_COVERAGE" "$MIN_SOURCE_COVERAGE" "$CORE_COVERAGE" "$MIN_CORE_COVERAGE"
print "Detailed report: $REPORT"
