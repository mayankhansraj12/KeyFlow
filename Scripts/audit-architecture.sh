#!/bin/zsh

set -euo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"

typeset -i failures=0

report() {
    print -u2 -- "ERROR: $1"
    failures+=1
}

# Builds an extended regular expression that matches every Swift import
# declaration of one of the given modules, including:
#   - attributes: @preconcurrency, @_exported, @testable, @_spi(Name), ...
#   - access levels: public, package, internal, fileprivate, private
#   - scoped imports: import struct Module.Symbol, import func Module.symbol
#   - submodules: import Module.Submodule
#   - a declaration after a semicolon on the same line
import_pattern() {
    local modules="${(j:|:)@}"
    local attribute='@[A-Za-z_][A-Za-z0-9_]*(\([^)]*\))?[[:space:]]+'
    local access='(public|package|internal|fileprivate|private)[[:space:]]+'
    local kind='(typealias|struct|class|enum|protocol|let|var|func)[[:space:]]+'
    print -r -- "(^|;)[[:space:]]*(${attribute})*(${access})?(${attribute})*import[[:space:]]+(${kind})?(${modules})([.;[:space:]]|//|\$)"
}

# grep exits 1 for "no match" and 2 for an error; an error must not read as a
# clean result, so it is returned to the caller as status 2.
search() {
    local output
    local rc=0
    output="$(grep "$@")" || rc=$?
    (( rc <= 1 )) || return 2
    print -r -- "$output"
}

forbidden_core_modules=(
    AppKit Cocoa Carbon SwiftUI ApplicationServices CoreGraphics Quartz QuartzCore
    ServiceManagement ScreenCaptureKit AVFoundation CoreAudio AudioToolbox IOKit
    KeyFlowMultitouchBridge KeyFlowWindowServerBridge
)
forbidden_core_imports="$(import_pattern "${forbidden_core_modules[@]}")"
matches="$(search -R -n -E --include='*.swift' "$forbidden_core_imports" Sources/KeyFlowCore)" \
    || report "could not scan KeyFlowCore imports"
if [[ -n "${matches:-}" ]]; then
    report "KeyFlowCore imported a platform UI, service, or native bridge module:\n$matches"
fi

# Native bridges have exactly one importer in Sources. Tests must exercise
# them through that owner rather than importing the private ABI directly.
check_bridge_owner() {
    local module="$1"
    local owner="$2"
    local importers
    importers="$(search -R -l -E --include='*.swift' "$(import_pattern "$module")" Sources Tests)" \
        || { report "could not scan $module imports"; return }
    [[ -z "$importers" ]] && return

    local importer
    while IFS= read -r importer; do
        [[ "$importer" == "$owner" ]] || report "$module may be imported only by $owner (found in $importer)"
    done <<< "$importers"
}

check_bridge_owner KeyFlowMultitouchBridge Sources/KeyFlowApp/Platform/Input/RawMultitouchProvider.swift
check_bridge_owner KeyFlowWindowServerBridge Sources/KeyFlowApp/Platform/Windows/WindowCatalog.swift

# The design system takes plain values and bindings so every page can reuse
# it; it must not reach into application state or the domain model.
design_system_coupling="$(search -R -n -E --include='*.swift' \
    "\\bAppModel\\b|$(import_pattern KeyFlowCore)" Sources/KeyFlowApp/DesignSystem)" \
    || report "could not scan the design system"
if [[ -n "${design_system_coupling:-}" ]]; then
    report "Sources/KeyFlowApp/DesignSystem must not use AppModel or import KeyFlowCore:\n$design_system_coupling"
fi

exception_limit() {
    local relative_path="$1"
    awk -F'|' -v relative_path="$relative_path" '$1 == relative_path { print $2; exit }' Config/ArchitectureExceptions.txt
}

while IFS= read -r file; do
    relative="${file#./}"
    lines="$(wc -l < "$relative" | tr -d ' ')"
    if [[ "$relative" == Tests/* ]]; then
        default_limit=700
    else
        default_limit=450
    fi
    recorded_limit="$(exception_limit "$relative")"
    allowed="${recorded_limit:-$default_limit}"
    if (( lines > allowed )); then
        report "$relative has $lines lines; allowed maximum is $allowed. Split behavior by feature ownership."
    elif [[ -n "$recorded_limit" ]] && (( lines < recorded_limit )); then
        report "$relative was reduced to $lines lines; lower or remove its $recorded_limit-line exception so it cannot regrow."
    fi
done < <(find Sources Tests -type f \( -name '*.swift' -o -name '*.c' -o -name '*.h' \) -print | LC_ALL=C sort)

while IFS='|' read -r exception_path maximum reason; do
    [[ -z "$exception_path" || "$exception_path" == \#* ]] && continue
    [[ -f "$exception_path" ]] || report "architecture exception references missing file: $exception_path"
done < Config/ArchitectureExceptions.txt

if (( failures > 0 )); then
    exit 1
fi

print "Architecture audit passed"
