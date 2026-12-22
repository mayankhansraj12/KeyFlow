#!/bin/zsh

set -euo pipefail

ROOT="${0:A:h:h}"
INFO_PLIST="$ROOT/Resources/Info.plist"
PRIVACY_MANIFEST="$ROOT/Resources/PrivacyInfo.xcprivacy"
RELEASE_POLICY="$ROOT/Resources/ReleasePolicy.plist"

function fail() {
    print -u2 "Production audit failed: $1"
    exit 1
}

[[ -s "$INFO_PLIST" ]] || fail "missing or empty Resources/Info.plist"
IDENTIFIER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$INFO_PLIST")"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$INFO_PLIST")"

# The release notes for the version in Info.plist are what the release
# workflow publishes and what the app bundles for What's New, so they must
# exist before any credentialed step runs.
for required in \
    "$INFO_PLIST" \
    "$PRIVACY_MANIFEST" \
    "$RELEASE_POLICY" \
    "$ROOT/Resources/KeyFlow.entitlements" \
    "$ROOT/Resources/ThirdPartyNotices.txt" \
    "$ROOT/README.md" \
    "$ROOT/CHANGELOG.md" \
    "$ROOT/CONTRIBUTING.md" \
    "$ROOT/CODE_OF_CONDUCT.md" \
    "$ROOT/SECURITY.md" \
    "$ROOT/docs/README.md" \
    "$ROOT/docs/GETTING_STARTED.md" \
    "$ROOT/docs/FEATURES.md" \
    "$ROOT/docs/BUILDING.md" \
    "$ROOT/docs/ARCHITECTURE.md" \
    "$ROOT/docs/IMPLEMENTATION_STATUS.md" \
    "$ROOT/docs/MULTITOUCH_COMPATIBILITY.md" \
    "$ROOT/docs/PERFORMANCE.md" \
    "$ROOT/docs/PRIVACY.md" \
    "$ROOT/docs/GITHUB_PRODUCTION_CONTROLS.md" \
    "$ROOT/docs/RELEASE_CHECKLIST.md" \
    "$ROOT/docs/RELEASE_NOTES_$VERSION.md" \
    "$ROOT/docs/SUPPORT.md" \
    "$ROOT/docs/UPDATE_POLICY.md" \
    "$ROOT/.github/allowed_signers" \
    "$ROOT/LICENSE"; do
    [[ -s "$required" ]] || fail "missing or empty ${required#$ROOT/}"
done

plutil -lint "$INFO_PLIST" "$PRIVACY_MANIFEST" "$RELEASE_POLICY" "$ROOT/Resources/KeyFlow.entitlements" >/dev/null

MINIMUM_OS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$INFO_PLIST")"
CATEGORY="$(/usr/libexec/PlistBuddy -c 'Print :LSApplicationCategoryType' "$INFO_PLIST")"
SCREEN_CAPTURE_DESCRIPTION="$(/usr/libexec/PlistBuddy -c 'Print :NSScreenCaptureUsageDescription' "$INFO_PLIST")"
PRIVACY_POLICY_URL="$(/usr/libexec/PlistBuddy -c 'Print :KeyFlowPrivacyPolicyURL' "$INFO_PLIST")"
SUPPORT_URL="$(/usr/libexec/PlistBuddy -c 'Print :KeyFlowSupportURL' "$INFO_PLIST")"

[[ "$IDENTIFIER" == "app.keyflow.desktop" ]] || fail "unexpected bundle identifier: $IDENTIFIER"
[[ "$VERSION" =~ '^[0-9]+\.[0-9]+\.[0-9]+([-.][0-9A-Za-z.-]+)?$' ]] || fail "invalid semantic version: $VERSION"
[[ "$BUILD" =~ '^[1-9][0-9]*$' ]] || fail "build number must be a positive integer: $BUILD"
[[ "$MINIMUM_OS" == "15.0" ]] || fail "deployment target and Info.plist disagree: $MINIMUM_OS"
[[ "$CATEGORY" == "public.app-category.utilities" ]] || fail "unexpected application category: $CATEGORY"
[[ -n "$SCREEN_CAPTURE_DESCRIPTION" ]] || fail "NSScreenCaptureUsageDescription is empty"
# Screenshot copies list and copy files in the macOS screenshot folder or a
# user-chosen folder; macOS shows these strings if it asks for folder access.
for folder_key in \
    NSDesktopFolderUsageDescription \
    NSDocumentsFolderUsageDescription \
    NSDownloadsFolderUsageDescription \
    NSRemovableVolumesUsageDescription \
    NSNetworkVolumesUsageDescription; do
    FOLDER_DESCRIPTION="$(/usr/libexec/PlistBuddy -c "Print :$folder_key" "$INFO_PLIST" 2>/dev/null || true)"
    [[ -n "$FOLDER_DESCRIPTION" ]] || fail "$folder_key is missing or empty"
done
[[ "$PRIVACY_POLICY_URL" == https://* ]] || fail "privacy policy URL must use HTTPS"
[[ "$SUPPORT_URL" == https://* ]] || fail "support URL must use HTTPS"
grep -qF "MIT License" "$ROOT/LICENSE" || fail "repository license is not MIT"
grep -qF "open-source" "$ROOT/README.md" || fail "README does not identify KeyFlow as open source"

TRACKING="$(/usr/libexec/PlistBuddy -c 'Print :NSPrivacyTracking' "$PRIVACY_MANIFEST")"
[[ "$TRACKING" == "false" ]] || fail "privacy manifest unexpectedly enables tracking"
/usr/libexec/PlistBuddy -c 'Print :NSPrivacyTrackingDomains' "$PRIVACY_MANIFEST" >/dev/null
/usr/libexec/PlistBuddy -c 'Print :NSPrivacyCollectedDataTypes' "$PRIVACY_MANIFEST" >/dev/null
/usr/libexec/PlistBuddy -c 'Print :NSPrivacyAccessedAPITypes' "$PRIVACY_MANIFEST" >/dev/null

RELEASE_POLICY_SCHEMA="$(/usr/libexec/PlistBuddy -c 'Print :SchemaVersion' "$RELEASE_POLICY")"
RELEASE_CHANNEL="$(/usr/libexec/PlistBuddy -c 'Print :ReleaseChannel' "$RELEASE_POLICY")"
AUTOMATIC_UPDATES="$(/usr/libexec/PlistBuddy -c 'Print :AutomaticUpdatesEnabled' "$RELEASE_POLICY")"
RAW_MULTITOUCH_STABILITY="$(/usr/libexec/PlistBuddy -c 'Print :RawMultitouchStability' "$RELEASE_POLICY")"
[[ "$RELEASE_POLICY_SCHEMA" == "2" ]] || fail "unsupported release-policy schema: $RELEASE_POLICY_SCHEMA"
[[ "$RELEASE_CHANNEL" == "github-releases" ]] || fail "releases must use the GitHub Releases update channel"
[[ "$AUTOMATIC_UPDATES" == "true" ]] || fail "the release policy must declare the in-app updater"
[[ "$RAW_MULTITOUCH_STABILITY" == "experimental" ]] || fail "raw multitouch must remain experimental"

# The in-app updater: the feed is the latest release's signed manifest, and
# every trusted key must be a raw 32-byte Ed25519 public key.
UPDATE_ASSET="$(/usr/libexec/PlistBuddy -c 'Print :UpdateManifestAsset' "$RELEASE_POLICY")"
UPDATE_MANIFEST_URL="$(/usr/libexec/PlistBuddy -c 'Print :KeyFlowUpdateManifestURL' "$INFO_PLIST")"
[[ "$UPDATE_MANIFEST_URL" == "https://github.com/mayankhansraj12/KeyFlow/releases/latest/download/$UPDATE_ASSET" ]] \
    || fail "KeyFlowUpdateManifestURL must be the latest release's $UPDATE_ASSET: $UPDATE_MANIFEST_URL"
UPDATE_KEYS="$(plutil -extract KeyFlowUpdatePublicKeys json -o - "$INFO_PLIST" 2>/dev/null)" \
    || fail "Info.plist has no KeyFlowUpdatePublicKeys"
jq -e 'type == "array" and length > 0' <<<"$UPDATE_KEYS" >/dev/null \
    || fail "KeyFlowUpdatePublicKeys must list at least one key"
while IFS= read -r update_key; do
    [[ "$(print -rn -- "$update_key" | base64 -D 2>/dev/null | wc -c | tr -d ' ')" == "32" ]] \
        || fail "KeyFlowUpdatePublicKeys contains a value that is not a base64 Ed25519 public key"
done < <(jq -r '.[]' <<<"$UPDATE_KEYS")
SELF_SIGNED_REQUIREMENT="$(/usr/libexec/PlistBuddy -c 'Print :SelfSignedDesignatedRequirement' "$RELEASE_POLICY")"
[[ "$SELF_SIGNED_REQUIREMENT" == 'identifier "app.keyflow.desktop" and '* ]] \
    || fail "SelfSignedDesignatedRequirement must constrain the KeyFlow bundle identifier"

# Required-reason APIs: every category used in Sources must be declared with
# at least one approved reason. The reasons themselves are reviewed in
# docs/PRIVACY.md; this check only prevents an undeclared new use.
MANIFEST_JSON="$(plutil -convert json -o - "$PRIVACY_MANIFEST")" \
    || fail "privacy manifest cannot be converted to JSON"
function require_required_reason_category() {
    local category="$1"
    local pattern="$2"
    local users
    local rc
    set +e
    users="$(cd "$ROOT" && grep -R -l -E --include='*.swift' --include='*.c' --include='*.h' "$pattern" Sources)"
    rc=$?
    set -e
    (( rc == 1 )) && return
    (( rc == 0 )) || fail "could not scan Sources for $category APIs"
    jq -e --arg category "$category" '
        .NSPrivacyAccessedAPITypes
        | any(.NSPrivacyAccessedAPIType == $category
            and ((.NSPrivacyAccessedAPITypeReasons // []) | length > 0))
    ' <<<"$MANIFEST_JSON" >/dev/null \
        || fail "privacy manifest does not declare $category, used by: ${(j:, :)${(f)users}}"
}
require_required_reason_category NSPrivacyAccessedAPICategoryUserDefaults \
    '\b(NS)?UserDefaults\b'
require_required_reason_category NSPrivacyAccessedAPICategorySystemBootTime \
    '\bsystemUptime\b|\bmach_absolute_time\b|kern\.boottime'
require_required_reason_category NSPrivacyAccessedAPICategoryFileTimestamp \
    '\b(creationDate|modificationDate|contentModificationDate|contentAccessDate|attributeModificationDate)(Key)?\b|\battributesOfItem\b|\bgetattrlist\b|\b[fl]?stat\('
require_required_reason_category NSPrivacyAccessedAPICategoryDiskSpace \
    '\bvolume(Available|Total)Capacity|\bsystemFreeSize\b|\bsystemSize\b|\bstatv?fs\('
require_required_reason_category NSPrivacyAccessedAPICategoryActiveKeyboards \
    '\bactiveInputModes\b'

# Import bans, bridge ownership, and file-growth budgets share one
# implementation so the release gate cannot drift from normal validation.
"$ROOT/Scripts/audit-architecture.sh" >/dev/null \
    || fail "architecture audit failed; run Scripts/audit-architecture.sh for details"

SCHEMA="$(sed -nE 's/.*currentSchemaVersion = ([0-9]+).*/\1/p' \
    "$ROOT/Sources/KeyFlowCore/Configuration/KeyFlowConfiguration.swift")"
[[ -n "$SCHEMA" ]] || fail "could not determine current configuration schema"
grep -qF "Schema-${SCHEMA} JSON" "$ROOT/docs/IMPLEMENTATION_STATUS.md" \
    || fail "implementation status does not document schema $SCHEMA"

# Capture the file list before matching: piping into `grep -q` under
# pipefail can turn an early match into a SIGPIPE failure that reads as "no
# match". Untracked, non-ignored files are included because `git add -A` would
# publish them.
REPOSITORY_FILES="$(git -C "$ROOT" ls-files --cached --others --exclude-standard)" \
    || fail "could not list repository files"
SENSITIVE_PATTERN='(^|/)(\.DS_Store|\.env|\.local-signing|\.codex|\.claude|\.cursor|\.keyflow)(/|$)|\.(cer|key|pem|p8|p12|mobileprovision|keychain|keychain-db)$'
set +e
SENSITIVE_FILES="$(grep -E "$SENSITIVE_PATTERN" <<<"$REPOSITORY_FILES")"
rc=$?
set -e
(( rc != 0 )) || fail "sensitive or generated material is tracked or staged for publication:\n$SENSITIVE_FILES"
(( rc == 1 )) || fail "could not scan the repository file list"

# Whitespace errors in every tracked file's working copy (compared with the
# empty tree, so a clean CI checkout is checked too) and in every untracked,
# non-ignored file.
EMPTY_TREE="$(git -C "$ROOT" hash-object -t tree /dev/null)"
if ! WHITESPACE_ERRORS="$(git -C "$ROOT" diff --check "$EMPTY_TREE" 2>&1)"; then
    fail "whitespace errors in tracked files:\n$WHITESPACE_ERRORS"
fi
while IFS= read -r untracked; do
    [[ -n "$untracked" ]] || continue
    set +e
    WHITESPACE_ERRORS="$(git -C "$ROOT" diff --no-index --check /dev/null "$untracked" 2>&1)"
    rc=$?
    set -e
    # --no-index exits 1 for "files differ" and sets bit 2 for whitespace errors.
    (( rc == 0 || rc == 1 )) || fail "whitespace errors in untracked files:\n$WHITESPACE_ERRORS"
done < <(git -C "$ROOT" ls-files --others --exclude-standard)

for script in "$ROOT"/Scripts/*.sh; do
    zsh -n "$script" || fail "invalid zsh syntax in ${script#$ROOT/}"
done
print "Production metadata audit passed (KeyFlow $VERSION build $BUILD, schema $SCHEMA)"
