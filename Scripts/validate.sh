#!/bin/zsh

set -euo pipefail

ROOT="${0:A:h:h}"
cd "$ROOT"

Scripts/audit-architecture.sh
python3 Scripts/audit-documentation.py
python3 Scripts/audit-tests.py
swift format lint --strict --recursive Sources Tests Package.swift
Scripts/test.sh all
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
