#!/bin/zsh

# Creates this maintainer's Ed25519 update-signing key (once) and makes sure
# its public key is listed in Resources/Info.plist under KeyFlowUpdatePublicKeys.
#
# The private key stays in .local-signing/update-signing-key (ignored by Git,
# mode 0600). Back it up somewhere safe: without it, no later release can be
# installed by KeyFlow's in-app updater. Store a copy as the
# KEYFLOW_UPDATE_SIGNING_KEY secret of the GitHub `production` environment
# (Scripts/store-release-secrets.sh does this).

set -euo pipefail

ROOT="${0:A:h:h}"
KEY_FILE="$ROOT/.local-signing/update-signing-key"
INFO_PLIST="$ROOT/Resources/Info.plist"

install -d -m 700 "$ROOT/.local-signing"
if [[ ! -f "$KEY_FILE" ]]; then
    swift "$ROOT/Scripts/update-signing.swift" generate-key "$KEY_FILE" >/dev/null
    print "Created a new update-signing key in ${KEY_FILE#$ROOT/}. Back it up now."
fi
chmod 600 "$KEY_FILE"

PUBLIC_KEY="$(KEYFLOW_UPDATE_SIGNING_KEY_FILE="$KEY_FILE" swift "$ROOT/Scripts/update-signing.swift" public-key)"
[[ -n "$PUBLIC_KEY" ]] || { print -u2 "Could not derive the public key"; exit 1; }

if plutil -extract KeyFlowUpdatePublicKeys json -o - "$INFO_PLIST" 2>/dev/null | grep -qF "\"$PUBLIC_KEY\""; then
    print "Public key already trusted by Resources/Info.plist: $PUBLIC_KEY"
    exit 0
fi

# Inserted as text, not with PlistBuddy, so the file keeps its formatting and
# the review diff shows only the new key. Existing keys stay trusted, which
# lets installed copies accept releases signed by either key during rotation.
PUBLIC_KEY="$PUBLIC_KEY" python3 - "$INFO_PLIST" <<'PYTHON'
import os
import sys

path = sys.argv[1]
key = os.environ["PUBLIC_KEY"]
text = open(path, encoding="utf-8").read()
marker = "    <key>KeyFlowUpdatePublicKeys</key>\n    <array>\n"
if marker in text:
    text = text.replace(marker, marker + f"        <string>{key}</string>\n", 1)
else:
    closing = "</dict>\n</plist>"
    if not text.rstrip().endswith(closing):
        sys.exit("Resources/Info.plist does not end with </dict></plist>")
    entry = f"{marker}        <string>{key}</string>\n    </array>\n"
    text = text.rstrip()[: -len(closing)] + entry + closing + "\n"
open(path, "w", encoding="utf-8").write(text)
PYTHON
plutil -lint "$INFO_PLIST" >/dev/null
print "Added the public key to Resources/Info.plist: $PUBLIC_KEY"
