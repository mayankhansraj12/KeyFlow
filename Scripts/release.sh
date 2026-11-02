#!/bin/zsh

# Developer ID release pipeline.
#
#   Scripts/release.sh             build, then sign (local maintainer flow)
#   Scripts/release.sh build       source preflight, full validation, and the
#                                  universal executable; needs no credentials
#   Scripts/release.sh sign [BIN]  package, sign, notarize, staple, and checksum
#                                  a universal executable built by `build`
#
# The phases are separate so CI can validate and compile in a job that holds no
# signing material, and sign in another job that runs no tests or build tools.
#
# Signing environment:
#   DEVELOPER_ID_APPLICATION  full "Developer ID Application: …" identity
#   DEVELOPER_TEAM_ID         10-character Apple Developer Team ID
#   NOTARY_PROFILE            notarytool keychain profile name
#   CODE_SIGN_KEYCHAIN        optional keychain holding the identity
#   NOTARY_KEYCHAIN           optional keychain holding the notary profile
#   KEYFLOW_RELEASE_VERIFIED_COMMIT
#                             commit already accepted by release-preflight.sh in
#                             a previous job; `sign` then checks HEAD instead of
#                             repeating the networked preflight

set -euo pipefail

ROOT="${0:A:h:h}"
PHASE="${1:-all}"
RELEASE_DIR="$ROOT/release"
APP_DIR="$ROOT/dist/KeyFlow.app"
INFO_PLIST="$ROOT/Resources/Info.plist"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST")"
ARCHIVE_NAME="KeyFlow-$VERSION.zip"
DMG_NAME="KeyFlow-$VERSION.dmg"
ARCHIVE="$RELEASE_DIR/$ARCHIVE_NAME"
DMG="$RELEASE_DIR/$DMG_NAME"
DEFAULT_UNIVERSAL_BINARY="$RELEASE_DIR/KeyFlowApp-universal"
APP_NOTARY_RESULT="$RELEASE_DIR/notarization-app.json"
DMG_NOTARY_RESULT="$RELEASE_DIR/notarization-dmg.json"

function fail() {
    print -u2 "Release failed: $1"
    exit 1
}

function build_phase() {
    "$ROOT/Scripts/release-preflight.sh"
    rm -rf "$RELEASE_DIR"
    mkdir -p "$RELEASE_DIR"
    "$ROOT/Scripts/validate.sh"
    "$ROOT/Scripts/build-universal.sh" release "$DEFAULT_UNIVERSAL_BINARY"
    (cd "$RELEASE_DIR" && shasum -a 256 "${DEFAULT_UNIVERSAL_BINARY:t}" > "${DEFAULT_UNIVERSAL_BINARY:t}.sha256")
    print "Release build complete: $DEFAULT_UNIVERSAL_BINARY"
}

function sign_phase() {
    local universal_binary="${1:-$DEFAULT_UNIVERSAL_BINARY}"
    local identity="${DEVELOPER_ID_APPLICATION:-}"
    local notary_profile="${NOTARY_PROFILE:-}"
    local team_id="${DEVELOPER_TEAM_ID:-}"
    local signing_keychain_args=()
    local notary_keychain_args=()
    local staging

    [[ "$identity" == Developer\ ID\ Application:* ]] || {
        print -u2 "Set DEVELOPER_ID_APPLICATION to the full 'Developer ID Application: …' identity."
        exit 64
    }
    [[ -n "$notary_profile" ]] || {
        print -u2 "Set NOTARY_PROFILE to a notarytool keychain profile."
        exit 64
    }
    [[ "$team_id" =~ '^[A-Z0-9]{10}$' ]] || fail "set DEVELOPER_TEAM_ID to the 10-character Apple Developer Team ID"
    [[ -n "${CODE_SIGN_KEYCHAIN:-}" ]] && signing_keychain_args=(--keychain "$CODE_SIGN_KEYCHAIN")
    [[ -n "${NOTARY_KEYCHAIN:-}" ]] && notary_keychain_args=(--keychain "$NOTARY_KEYCHAIN")

    local identities
    identities="$(security find-identity -v -p codesigning ${CODE_SIGN_KEYCHAIN:+"$CODE_SIGN_KEYCHAIN"})" \
        || fail "could not list code-signing identities"
    grep -Fq "$identity" <<<"$identities" || fail "Developer ID identity was not found: $identity"

    if [[ -n "${KEYFLOW_RELEASE_VERIFIED_COMMIT:-}" ]]; then
        [[ "$(git -C "$ROOT" rev-parse HEAD)" == "$KEYFLOW_RELEASE_VERIFIED_COMMIT" ]] \
            || fail "HEAD is not the commit accepted by the release preflight ($KEYFLOW_RELEASE_VERIFIED_COMMIT)"
        [[ -z "$(git -C "$ROOT" status --porcelain --untracked-files=all)" ]] \
            || fail "the working tree must be clean, including untracked files"
    else
        "$ROOT/Scripts/release-preflight.sh"
    fi

    [[ -x "$universal_binary" ]] || fail "universal executable not found: $universal_binary (run '$0 build' first)"
    lipo "$universal_binary" -verify_arch arm64 x86_64

    rm -f "$ARCHIVE" "$DMG" "$APP_NOTARY_RESULT" "$DMG_NOTARY_RESULT" "$RELEASE_DIR/SHA256SUMS"
    mkdir -p "$RELEASE_DIR"
    staging="$(mktemp -d)"
    trap "rm -rf '$staging'" EXIT

    KEYFLOW_EXECUTABLE="$universal_binary" \
    CODE_SIGN_IDENTITY="$identity" \
    CODE_SIGN_TIMESTAMP=1 \
        "$ROOT/Scripts/build-app.sh" release

    "$ROOT/Scripts/verify-app.sh" "$APP_DIR"
    codesign --verify --deep --strict --verbose=2 "$APP_DIR"
    local app_signature
    app_signature="$(codesign -d --verbose=4 "$APP_DIR" 2>&1)"
    grep -q "Runtime Version" <<<"$app_signature" || fail "the app is not signed with the Hardened Runtime"
    grep -Fq "Authority=$identity" <<<"$app_signature" || fail "the app is not signed by $identity"
    grep -Fq "TeamIdentifier=$team_id" <<<"$app_signature" || fail "the app is not signed for team $team_id"

    ditto -c -k --keepParent "$APP_DIR" "$ARCHIVE"
    xcrun notarytool submit "$ARCHIVE" \
        --keychain-profile "$notary_profile" \
        "${notary_keychain_args[@]}" \
        --wait \
        --output-format json > "$APP_NOTARY_RESULT"
    [[ "$(plutil -extract status raw -o - "$APP_NOTARY_RESULT")" == "Accepted" ]] || fail "app notarization was not accepted"
    xcrun stapler staple "$APP_DIR"
    xcrun stapler validate "$APP_DIR"
    spctl --assess --type execute --verbose=2 "$APP_DIR"
    rm -f "$ARCHIVE"
    ditto -c -k --keepParent "$APP_DIR" "$ARCHIVE"

    mkdir -p "$staging/KeyFlow"
    ditto "$APP_DIR" "$staging/KeyFlow/KeyFlow.app"
    ln -s /Applications "$staging/KeyFlow/Applications"
    hdiutil create \
        -volname "KeyFlow" \
        -srcfolder "$staging/KeyFlow" \
        -format UDZO \
        -ov \
        "$DMG"
    codesign --force --sign "$identity" "${signing_keychain_args[@]}" --timestamp "$DMG"

    xcrun notarytool submit "$DMG" \
        --keychain-profile "$notary_profile" \
        "${notary_keychain_args[@]}" \
        --wait \
        --output-format json > "$DMG_NOTARY_RESULT"
    [[ "$(plutil -extract status raw -o - "$DMG_NOTARY_RESULT")" == "Accepted" ]] || fail "DMG notarization was not accepted"
    xcrun stapler staple "$DMG"
    xcrun stapler validate "$DMG"
    spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG"

    # Relative names so users can run `shasum -a 256 -c SHA256SUMS` next to the
    # downloaded files. Notarization responses are workflow evidence only.
    (cd "$RELEASE_DIR" && shasum -a 256 "$DMG_NAME" "$ARCHIVE_NAME" > SHA256SUMS)
    print "Release complete: $DMG, $ARCHIVE, $RELEASE_DIR/SHA256SUMS"
}

case "$PHASE" in
    build)
        build_phase
        ;;
    sign)
        sign_phase "${2:-}"
        ;;
    all)
        build_phase
        KEYFLOW_RELEASE_VERIFIED_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"
        sign_phase
        ;;
    *)
        print -u2 "Usage: $0 [all|build|sign [universal-executable]]"
        exit 64
        ;;
esac
