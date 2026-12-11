#!/bin/zsh

set -euo pipefail

ROOT="${0:A:h:h}"
MODE="${1:-all}"
PERFORMANCE_FILTER='performanceBudget'
# SwiftUI render suites lay views out on the main thread. Run in parallel with
# everything else they can starve main-actor timers that other tests wait on,
# so the functional suite runs them afterwards, serially.
RENDER_FILTER='RenderTests'

if (( $# > 0 )); then
    shift
fi

cd "$ROOT"

case "$MODE" in
    all)
        swift test "$@"
        ;;
    functional)
        swift test "$@" --skip "$PERFORMANCE_FILTER" --skip "$RENDER_FILTER"
        swift test "$@" --filter "$RENDER_FILTER" --skip "$PERFORMANCE_FILTER" --no-parallel
        ;;
    parallel)
        swift test "$@" --skip "$PERFORMANCE_FILTER" --skip "$RENDER_FILTER"
        ;;
    render)
        swift test "$@" --filter "$RENDER_FILTER" --skip "$PERFORMANCE_FILTER" --no-parallel
        ;;
    performance)
        swift test "$@" --filter "$PERFORMANCE_FILTER"
        ;;
    *)
        print -u2 "Usage: $0 [all|functional|parallel|render|performance] [swift test options]"
        exit 64
        ;;
esac
