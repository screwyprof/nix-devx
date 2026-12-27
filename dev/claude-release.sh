#!/usr/bin/env bash
# Check that Anthropic signed the checksums of the pinned claude-code, and say how old the release is.
# Usage: dev/claude-release.sh [manifest.zst.json, default: the pinned one] [base URL]
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
base="${2:-https://downloads.claude.ai}"
# From https://code.claude.com/docs/en/setup#binary-integrity-and-code-signing, not from where the key is.
fingerprint=31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE

if [ -n "${1:-}" ]; then
  manifest="$1"
else
  nixpkgs="$(nix eval --impure --raw --expr "(builtins.getFlake \"git+file://$root\").inputs.nixpkgs-claude.outPath")"
  manifest="$nixpkgs/pkgs/by-name/cl/claude-code/manifest.zst.json"
fi

version="$(jq -er .version "$manifest")"
built="$(jq -er .buildDate "$manifest")"

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
curl -fsS "$base/keys/claude-code.asc" -o "$work/key.asc"
curl -fsS "$base/claude-code-releases/$version/manifest.zst.json.sig" -o "$work/sig"

export GNUPGHOME="$work/gnupg"
mkdir -m 700 "$GNUPGHOME"
echo no-secmem-warning > "$GNUPGHOME/gpg.conf" # a cage cannot lock memory; nothing here is secret
gpg --quiet --batch --import "$work/key.asc"
status="$(gpg --batch --status-fd 1 --verify "$work/sig" "$manifest" 2> /dev/null)" || true

# VALIDSIG ends with the fingerprint of the primary key. gpg prints it for a revoked or expired key too, so any
# signature that is not plainly good refuses the file.
if grep -Eq '^\[GNUPG:\] (REVKEYSIG|EXPKEYSIG|EXPSIG|BADSIG|ERRSIG) ' <<< "$status" ||
  ! grep -Eq "^\[GNUPG:\] VALIDSIG .* $fingerprint\$" <<< "$status"; then
  echo "claude-code $version: PROBLEM not signed by Anthropic"
  exit 1
fi

age="$(jq -nr --arg built "$built" '(now - ($built | fromdateiso8601)) / 86400 | floor')"
echo "claude-code $version: signed by Anthropic, released ${built%T*}, $age days ago"
