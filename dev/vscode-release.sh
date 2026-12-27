#!/usr/bin/env bash
# Compare the pinned VS Code releases with what Microsoft publishes, and say when a newer one is out.
# Usage: dev/vscode-release.sh [releases.json]       check
#        dev/vscode-release.sh --pin [releases.json] pin what `nixpkgs-vscode` has, keeping the release before it
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
pin=
if [ "${1:-}" = --pin ]; then
  pin=1
  shift
fi
releases="${1:-$root/modules/editors/vscode-releases.json}"
min_age_days=14
update=https://update.code.visualstudio.com
github=https://api.github.com/repos/microsoft/vscode
servers=(cli-alpine-arm64 cli-alpine-x64 server-linux-arm64 server-linux-x64)

# Microsoft's own checksum of artifact $2 at commit $1. A HEAD request: nothing is downloaded.
published_hash() {
  local hex
  hex="$(curl -fsSI -o /dev/null -w '%header{x-sha256}' "$update/commit:$1/$2/stable")"
  [[ $hex =~ ^[0-9a-f]{64}$ ]] || {
    echo "no checksum published for $2 at $1" >&2
    return 1
  }
  nix hash convert --hash-algo sha256 --to sri "$hex"
}

released() {
  curl -fsS "$github/releases/tags/$1" | jq -er '.published_at[:10]'
}

# What nixpkgs-vscode has: the version, the commit, and the hash of the app for each platform.
app="$(nix eval --json --impure --expr "
  let
    f = builtins.getFlake \"git+file://$root\";
    vscode = system: (import f.inputs.nixpkgs-vscode { inherit system; overlays = [ ]; config.allowUnfree = true; }).vscode;
    mac = vscode \"aarch64-darwin\";
  in {
    inherit (mac) version;
    commit = mac.rev;
    hashes = {
      darwin-arm64 = mac.src.outputHash;
      linux-arm64 = (vscode \"aarch64-linux\").src.outputHash;
      linux-x64 = (vscode \"x86_64-linux\").src.outputHash;
    };
  }")"
version="$(jq -r .version <<< "$app")"
commit="$(jq -r .commit <<< "$app")"

if [ -n "$pin" ]; then
  if [ "$(jq -r '.[0].commit' "$releases")" = "$commit" ]; then
    echo "VS Code $version is already pinned"
    exit 0
  fi
  hashes='{}'
  for artifact in "${servers[@]}"; do
    hash="$(published_hash "$commit" "$artifact")"
    hashes="$(jq --arg a "$artifact" --arg h "$hash" '.[$a] = $h' <<< "$hashes")"
  done
  date="$(released "$version")"
  new="$(jq --argjson app "$app" --argjson hashes "$hashes" --arg date "$date" \
    '[{ version: $app.version, commit: $app.commit, released: $date, hashes: $hashes }] + .[:1]' "$releases")"
  printf '%s\n' "$new" > "$releases"
  echo "pinned VS Code $version, released $date"
  exit 0
fi

failed=
problem() {
  echo "VS Code $1: PROBLEM $2"
  failed=1
}

[ "$(jq -r '.[0].commit' "$releases")" = "$commit" ] ||
  problem "$version" "nixpkgs-vscode has it, but it is not the first release listed"
for artifact in darwin-arm64 linux-arm64 linux-x64; do
  hash="$(published_hash "$commit" "$artifact")"
  [ "$(jq -r --arg a "$artifact" '.hashes[$a]' <<< "$app")" = "$hash" ] ||
    problem "$version" "the $artifact app in nixpkgs-vscode is not Microsoft's"
done

while IFS= read -r release; do
  v="$(jq -r .version <<< "$release")"
  c="$(jq -r .commit <<< "$release")"
  for artifact in "${servers[@]}"; do
    hash="$(published_hash "$c" "$artifact")"
    [ "$(jq -r --arg a "$artifact" '.hashes[$a]' <<< "$release")" = "$hash" ] ||
      problem "$v" "$artifact is not Microsoft's"
  done
  tag="$(curl -fsS "$github/git/ref/tags/$v" | jq -er .object.sha)"
  [ "$tag" = "$c" ] || problem "$v" "the tag on GitHub is $tag, listed as $c"
  date="$(released "$v")"
  [ "$date" = "$(jq -r .released <<< "$release")" ] || problem "$v" "released $date, listed otherwise"
  age="$(jq -nr --arg d "$date" '(now - ("\($d)T00:00:00Z" | fromdateiso8601)) / 86400 | floor')"
  if [ "$age" -lt "$min_age_days" ] && ! jq -e '.early // "" | length > 0' <<< "$release" > /dev/null; then
    problem "$v" "released less than $min_age_days days ago"
  fi
  echo "VS Code $v: released $date, $age days ago"
done < <(jq -c '.[]' "$releases")

latest="$(curl -fsS "$update/api/update/darwin-arm64/stable/latest" | jq -er .productVersion)"
[ "$latest" = "$version" ] || echo "VS Code $latest is available"
[ -z "$failed" ]
