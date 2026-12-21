#!/bin/zsh

# Source gate for a release. It needs no signing credentials and runs before
# any of them are loaded. It requires:
#   - a clean worktree whose HEAD is the pushed tip of $RELEASE_REMOTE/$RELEASE_BRANCH;
#   - an annotated tag on HEAD, pushed, and
#     signed either with an SSH key listed in .github/allowed_signers or with
#     an OpenPGP key present in the active GnuPG keyring;
#   - release notes and, for a stable release, a dated changelog entry for the
#     version, no longer marked unreleased;
# The tag is $KEYFLOW_RELEASE_TAG: v<version> for a stable release (the
# default) or v<version>-beta.<n> for a beta, whose documentation stays
# unreleased until the stable release.
#   - the documentation and production audits.

set -euo pipefail

ROOT="${0:A:h:h}"
INFO_PLIST="$ROOT/Resources/Info.plist"
ALLOWED_SIGNERS="$ROOT/.github/allowed_signers"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST")"
EXPECTED_TAG="${KEYFLOW_RELEASE_TAG:-v$VERSION}"
RELEASE_NOTES="$ROOT/docs/RELEASE_NOTES_$VERSION.md"
BRANCH="${RELEASE_BRANCH:-main}"
REMOTE="${RELEASE_REMOTE:-origin}"

function fail() {
    print -u2 "Release preflight failed: $1"
    exit 1
}

if [[ "$EXPECTED_TAG" == "v$VERSION" ]]; then
    CHANNEL=stable
elif [[ "$EXPECTED_TAG" =~ "^v${VERSION//./\\.}-beta\.[0-9]+\$" ]]; then
    CHANNEL=beta
else
    fail "the release tag $EXPECTED_TAG must be v$VERSION or v$VERSION-beta.<n>"
fi

git -C "$ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
    || fail "the source directory is not a Git worktree"
[[ -z "$(git -C "$ROOT" status --porcelain --untracked-files=all)" ]] \
    || fail "the working tree must be clean, including untracked files"

HEAD_COMMIT="$(git -C "$ROOT" rev-parse HEAD)"
TAG_COMMIT="$(git -C "$ROOT" rev-parse "$EXPECTED_TAG^{commit}" 2>/dev/null)" \
    || fail "create the signed release tag $EXPECTED_TAG on the reviewed commit"
[[ "$TAG_COMMIT" == "$HEAD_COMMIT" ]] \
    || fail "$EXPECTED_TAG points to $TAG_COMMIT instead of HEAD $HEAD_COMMIT"
[[ "$(git -C "$ROOT" cat-file -t "$EXPECTED_TAG")" == "tag" ]] \
    || fail "$EXPECTED_TAG must be an annotated tag (git tag -s), not a lightweight tag"

function allowed_signer_keys() {
    [[ -f "$ALLOWED_SIGNERS" ]] || return 0
    grep -Ev '^[[:space:]]*(#|$)' "$ALLOWED_SIGNERS" || true
}

TAG_OBJECT="$(git -C "$ROOT" cat-file tag "$EXPECTED_TAG")"
VERIFY_CONFIGURATION=()
case "$TAG_OBJECT" in
    *"-----BEGIN SSH SIGNATURE-----"*)
        [[ -n "$(allowed_signer_keys)" ]] \
            || fail "$EXPECTED_TAG is SSH-signed, but .github/allowed_signers lists no key. Add your signing key to .github/allowed_signers (see the instructions in that file) through a reviewed pull request, then re-tag."
        VERIFY_CONFIGURATION=(-c "gpg.ssh.allowedSignersFile=$ALLOWED_SIGNERS")
        ;;
    *"-----BEGIN PGP SIGNATURE-----"*)
        # Verified against the active GnuPG keyring. The release workflow
        # imports only the public key published in RELEASE_TAG_GPG_PUBLIC_KEY.
        ;;
    *)
        if [[ -z "$(allowed_signer_keys)" ]]; then
            fail "$EXPECTED_TAG is not SSH- or OpenPGP-signed, and .github/allowed_signers lists no key. Add your signing key to .github/allowed_signers, then create the tag with 'git tag -s $EXPECTED_TAG' using gpg.format=ssh."
        fi
        fail "$EXPECTED_TAG must be signed with an SSH key listed in .github/allowed_signers or with an OpenPGP key (git tag -s)"
        ;;
esac

if ! VERIFY_OUTPUT="$(git -C "$ROOT" "${VERIFY_CONFIGURATION[@]}" verify-tag "$EXPECTED_TAG" 2>&1)"; then
    print -u2 -- "$VERIFY_OUTPUT"
    fail "the signature on $EXPECTED_TAG could not be verified against a trusted release key"
fi

REMOTE_BRANCH_COMMIT="$(git -C "$ROOT" ls-remote --exit-code "$REMOTE" "refs/heads/$BRANCH" | awk 'NR == 1 { print $1 }')" \
    || fail "could not verify $REMOTE/$BRANCH"
[[ "$REMOTE_BRANCH_COMMIT" == "$HEAD_COMMIT" ]] \
    || fail "$REMOTE/$BRANCH is $REMOTE_BRANCH_COMMIT instead of HEAD $HEAD_COMMIT"

REMOTE_TAG_COMMIT="$(git -C "$ROOT" ls-remote --exit-code "$REMOTE" "refs/tags/$EXPECTED_TAG^{}" | awk 'NR == 1 { print $1 }')" \
    || fail "the signed tag $EXPECTED_TAG has not been pushed to $REMOTE"
[[ "$REMOTE_TAG_COMMIT" == "$HEAD_COMMIT" ]] \
    || fail "the pushed tag $EXPECTED_TAG resolves to $REMOTE_TAG_COMMIT instead of HEAD $HEAD_COMMIT"

# The release workflow publishes these notes verbatim.
[[ -s "$RELEASE_NOTES" ]] || fail "missing release notes ${RELEASE_NOTES#$ROOT/}"
if [[ "$CHANNEL" == stable ]]; then
    RELEASE_NOTES_TITLE="$(head -n 1 "$RELEASE_NOTES")"
    [[ "${RELEASE_NOTES_TITLE:l}" != *unreleased* ]] \
        || fail "${RELEASE_NOTES#$ROOT/} is still marked unreleased; finalize it before tagging"
    grep -Eq "^## ${VERSION//./\\.} — [0-9]{4}-[0-9]{2}-[0-9]{2}\$" "$ROOT/CHANGELOG.md" \
        || fail "CHANGELOG.md has no dated '## $VERSION — YYYY-MM-DD' entry"
    python3 "$ROOT/Scripts/audit-documentation.py" --require-released
else
    # A beta ships the draft notes; the version is still unreleased.
    python3 "$ROOT/Scripts/audit-documentation.py"
fi
"$ROOT/Scripts/audit-production.sh"
print "Release source preflight passed ($EXPECTED_TAG, $CHANNEL, $HEAD_COMMIT)"
