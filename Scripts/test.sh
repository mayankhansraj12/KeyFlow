#!/bin/zsh

set -euo pipefail

ROOT="${0:A:h:h}"
MODE="${1:-all}"
PERFORMANCE_FILTER='performanceBudget'

if (( $# > 0 )); then
    shift
fi

cd "$ROOT"

case "$MODE" in
    all)
        swift test "$@"
        ;;
    functional)
        swift test "$@" --skip "$PERFORMANCE_FILTER"
        ;;
    performance)
        swift test "$@" --filter "$PERFORMANCE_FILTER"
        ;;
    *)
        print -u2 "Usage: $0 [all|functional|performance] [swift test options]"
        exit 64
        ;;
esac
