#!/usr/bin/env bats

# Which claude a consumer gets changes only when someone moves the pin, and dev/claude-release.sh accepts a pin only
# when Anthropic signed its checksums. The fixtures are the key and the signature Anthropic published for the pinned
# release, so moving the pin fails here until its own signature is saved.

setup_file() {
  ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  NIXPKGS="$(nix eval --impure --raw --expr "(builtins.getFlake \"git+file://$ROOT\").inputs.nixpkgs-claude.outPath")"
  MANIFEST="$NIXPKGS/pkgs/by-name/cl/claude-code/manifest.zst.json"
  VERSION="$(jq -r .version "$MANIFEST")"
  export ROOT MANIFEST VERSION
}

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  cp -r "$BATS_TEST_DIRNAME/fixtures/claude-release" "$BATS_TEST_TMPDIR/published"
  PUBLISHED="$BATS_TEST_TMPDIR/published"
  PINNED="$BATS_TEST_TMPDIR/pinned.json"
  RELEASE="$PUBLISHED/claude-code-releases/$VERSION"
  install -m 644 "$MANIFEST" "$PINNED"
}

check() {
  run "$ROOT/dev/claude-release.sh" "$PINNED" "file://$PUBLISHED"
}

# sign_with_own_key [gpg options] -> replaces the published key and signature with our own, and writes a check script
# that trusts that key: trusts-own.sh.
sign_with_own_key() {
  export GNUPGHOME="$BATS_TEST_TMPDIR/own"
  mkdir -m 700 "$GNUPGHOME"
  echo no-secmem-warning > "$GNUPGHOME/gpg.conf"
  gpg --quiet --batch "$@" --passphrase '' \
    --quick-gen-key 'Anthropic <security@anthropic.com>' default default "${KEY_EXPIRES:-0}"
  gpg --armor --export > "$PUBLISHED/keys/claude-code.asc"
  gpg --quiet --batch "$@" --yes --detach-sign \
    -o "$RELEASE/manifest.zst.json.sig" "$PINNED"
  OWN="$(gpg --list-keys --with-colons | awk -F: '$1 == "fpr" { print $10; exit }')"
  sed "s/^fingerprint=.*/fingerprint=$OWN/" "$ROOT/dev/claude-release.sh" > "$BATS_TEST_TMPDIR/trusts-own.sh"
}

check_trusting_own_key() {
  run bash "$BATS_TEST_TMPDIR/trusts-own.sh" "$PINNED" "file://$PUBLISHED"
}

@test "nixpkgs-claude and nixpkgs-vscode are pinned to a commit, so nix flake update leaves them alone" {
  for input in nixpkgs-claude nixpkgs-vscode; do
    run jq -r --arg input "$input" '.nodes[.nodes.root.inputs[$input]].original.rev' "$ROOT/flake.lock"
    assert_output --regexp '^[0-9a-f]{40}$'
  done
}

# Each shell's lock carries its own copy of the pins, and nix does not refresh it when flake.nix changes.
@test "every shell uses the same pins" {
  shells=("$ROOT"/shells/*/flake.lock)
  assert [ -e "${shells[0]}" ]

  for input in nixpkgs-claude nixpkgs-vscode; do
    pin="$(jq -r --arg input "$input" '.nodes[$input].locked.rev' "$ROOT/flake.lock")"
    for lock in "${shells[@]}"; do
      run jq -r --arg input "$input" --arg lock "$lock" '"\($lock) \(.nodes[$input].locked.rev)"' "$lock"
      assert_output "$lock $pin"
    done
  done
}

@test "check: accepts the pinned release" {
  run "$ROOT/dev/claude-release.sh" "" "file://$PUBLISHED"
  assert_success
  assert_line --regexp "^claude-code $VERSION: signed by Anthropic, released [0-9-]{10}, [0-9]+ days ago\$"
}

@test "check: refuses a pinned checksum that Anthropic did not sign" {
  jq '.platforms["darwin-arm64"].checksum = "0"' "$MANIFEST" > "$PINNED"
  check
  assert_failure
  assert_output "claude-code $VERSION: PROBLEM not signed by Anthropic"
}

@test "check: refuses a signature by another key" {
  sign_with_own_key
  check
  assert_failure
  assert_output "claude-code $VERSION: PROBLEM not signed by Anthropic"
}

@test "check: refuses the right key once it is revoked" {
  sign_with_own_key
  check_trusting_own_key
  assert_success

  sed 's/^:---/---/' "$GNUPGHOME/openpgp-revocs.d/$OWN.rev" | gpg --quiet --batch --import
  gpg --armor --export > "$PUBLISHED/keys/claude-code.asc"
  check_trusting_own_key
  assert_failure
  assert_output "claude-code $VERSION: PROBLEM not signed by Anthropic"
}

@test "check: refuses the right key once it has expired" {
  KEY_EXPIRES=1d sign_with_own_key --faked-system-time 20260101T000000
  check_trusting_own_key
  assert_failure
  assert_output "claude-code $VERSION: PROBLEM not signed by Anthropic"
}

@test "check: refuses the right key once its signature has expired" {
  sign_with_own_key --faked-system-time 20260101T000000 --default-sig-expire 1d
  check_trusting_own_key
  assert_failure
  assert_output "claude-code $VERSION: PROBLEM not signed by Anthropic"
}

@test "check: says why when the published key is not a key" {
  echo junk > "$PUBLISHED/keys/claude-code.asc"
  check
  assert_failure
  assert_output --partial 'no valid OpenPGP data found'
}

@test "check: fails when nothing is published for the version" {
  jq '.version = "9.9.9"' "$MANIFEST" > "$PINNED"
  check
  assert_failure 37 # curl: no such file
}
