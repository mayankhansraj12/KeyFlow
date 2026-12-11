#!/bin/zsh

set -euo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"

Scripts/audit-architecture.sh
python3 Scripts/audit-documentation.py
python3 Scripts/audit-tests.py
swift format lint --strict --recursive Sources Tests Package.swift
# Functional tests run in parallel, with the SwiftUI render suites afterwards
# on their own (see Scripts/test.sh). Wall-clock budget tests then run on their
# own, serially, so they measure KeyFlow rather than the rest of the suite
# competing for the same cores.
Scripts/test.sh functional
Scripts/test.sh performance --no-parallel
swift build -c release -Xswiftc -warnings-as-errors -Xcc -Werror

for script in Scripts/*.sh; do
    zsh -n "$script"
done

plutil -lint Resources/Info.plist
plutil -lint Resources/PrivacyInfo.xcprivacy
plutil -lint Resources/ReleasePolicy.plist
plutil -lint Resources/KeyFlow.entitlements
Scripts/audit-production.sh

print "Validation passed"
