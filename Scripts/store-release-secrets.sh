#!/bin/zsh

# Stores the self-signed release material in the GitHub `production`
# environment so `.github/workflows/release.yml` can sign releases:
#
#   KEYFLOW_SELF_SIGNED_P12_BASE64    the "KeyFlow Local Development" identity
#   KEYFLOW_SELF_SIGNED_P12_PASSWORD  a new random password for that PKCS#12
#   RELEASE_KEYCHAIN_PASSWORD         a new random password for the CI keychain
#   KEYFLOW_UPDATE_SIGNING_KEY        the Ed25519 key that signs KeyFlow-update.json
#
# Usage: Scripts/store-release-secrets.sh [owner/repository]
#
# The identity is exported from the local signing keychain into a temporary
# folder, test-imported into a throwaway keychain the way CI does, sent to
# `gh secret set` on stdin (never as a command-line argument), and deleted.

set -euo pipefail

ROOT="${0:A:h:h}"
REPOSITORY="${1:-mayankhansraj12/KeyFlow}"
UPDATE_KEY="$ROOT/.local-signing/update-signing-key"
IDENTITY="KeyFlow Local Development"

function fail() {
    print -u2 "Storing release secrets failed: $1"
    exit 1
}

command -v gh >/dev/null || fail "GitHub CLI is required"
gh auth status >/dev/null 2>&1 || fail "GitHub CLI is not authenticated"
[[ -s "$UPDATE_KEY" ]] || fail "run Scripts/setup-update-signing.sh first"
gh api "repos/$REPOSITORY/environments/production" >/dev/null \
    || fail "the production environment does not exist in $REPOSITORY"

KEYCHAIN="$("$ROOT/Scripts/setup-local-signing.sh")"
WORK="$(mktemp -d)"
TEST_KEYCHAIN="$WORK/verify.keychain-db"
function cleanup() {
    security delete-keychain "$TEST_KEYCHAIN" 2>/dev/null || true
    rm -rf "$WORK"
}
trap cleanup EXIT INT TERM
umask 077

P12_PASSWORD="$(openssl rand -hex 24)"
KEYCHAIN_PASSWORD="$(openssl rand -hex 24)"
security export -k "$KEYCHAIN" -t identities -f pkcs12 -P "$P12_PASSWORD" -o "$WORK/identity.p12" >/dev/null \
    || fail "could not export the $IDENTITY identity"

# Prove the export imports and signs exactly as the release job will use it.
security create-keychain -p "$KEYCHAIN_PASSWORD" "$TEST_KEYCHAIN"
security unlock-keychain -p "$KEYCHAIN_PASSWORD" "$TEST_KEYCHAIN"
security import "$WORK/identity.p12" -k "$TEST_KEYCHAIN" -P "$P12_PASSWORD" -T /usr/bin/codesign >/dev/null
security find-identity -p codesigning "$TEST_KEYCHAIN" | grep -Fq "\"$IDENTITY\"" \
    || fail "the exported PKCS#12 does not contain the $IDENTITY signing identity"

function store() {
    local name="$1"
    gh secret set "$name" --env production --repo "$REPOSITORY" >/dev/null \
        || fail "could not store $name"
    print "Stored $name"
}

base64 -i "$WORK/identity.p12" | tr -d '\n' | store KEYFLOW_SELF_SIGNED_P12_BASE64
print -rn -- "$P12_PASSWORD" | store KEYFLOW_SELF_SIGNED_P12_PASSWORD
print -rn -- "$KEYCHAIN_PASSWORD" | store RELEASE_KEYCHAIN_PASSWORD
tr -d '\n' < "$UPDATE_KEY" | store KEYFLOW_UPDATE_SIGNING_KEY

print "Release secrets stored in the production environment of $REPOSITORY."
print "Run Scripts/audit-github-production.sh to confirm the full release configuration."
