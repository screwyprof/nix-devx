#!/usr/bin/env bats
#
# The vetted VS Code catalog: what gets installed is what modules/editors/vscode-catalog.json lists, nothing else.

bats_require_minimum_version 1.5.0

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert
  FLAKE_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  CATALOG="$FLAKE_ROOT/modules/editors/vscode-catalog.json"
  CHECK="$FLAKE_ROOT/dev/vscode-catalog.sh"
}

# Evaluate $1, with any further arguments passed to nix, with `f` (this flake), `pkgsFor system`,
# and `catalogOf entries` (the builder on another list).
nix_eval() {
  run --separate-stderr nix eval --raw --impure "${@:2}" --expr "$(expr_of "$1")"
}
expr_of() {
  printf '%s' "
    let
      f = builtins.getFlake \"git+file://$FLAKE_ROOT\";
      pkgsFor = system: import f.inputs.nixpkgs { inherit system; config.allowUnfree = true; };
      pkgs = pkgsFor builtins.currentSystem;
      entries = builtins.fromJSON (builtins.readFile \"\${f}/modules/editors/vscode-catalog.json\");
      catalogOf = entries: import \"\${f}/modules/editors/_vscode-catalog.nix\"
        { inherit (f.inputs) nixpkgs-vscode; inherit entries; } pkgs;
    in $1"
}

@test "every platform builds each extension at the listed version" {
  nix_eval 'builtins.toJSON (map (system: builtins.mapAttrs (_: e: builtins.seq e.drvPath e.version)
    (f.lib.vscodeCatalog (pkgsFor system))) [ "aarch64-linux" "x86_64-linux" "aarch64-darwin" ])'
  assert_success
  run jq -S 'unique' <<< "$output"
  assert_output "$(jq -S '[map_values(.version)]' "$CATALOG")"
}

@test "each entry is the extension it is named after" {
  nix_eval 'builtins.concatStringsSep "\n" (pkgs.lib.mapAttrsToList (id: e: "${id} ${pkgs.lib.toLower e.vscodeExtUniqueId}")
    (f.lib.vscodeCatalog pkgs))'
  assert_success
  assert_output "$(jq -r 'keys[] | "\(.) \(.)"' "$CATALOG")"
}

@test "a consumer's overlay cannot change any extension" {
  nix_eval 'let
      evil = pkgs.extend (_: _: { vscode-extensions = throw "used"; vscode-utils = throw "used"; });
      drvs = p: builtins.mapAttrs (_: e: e.drvPath) (f.lib.vscodeCatalog p);
    in if drvs evil == drvs pkgs then "same" else "changed"'
  assert_success
  assert_output same
}

@test "the user's own overlays are not read" {
  echo '[ (_: _: { vscode-extensions = throw "used"; vscode-utils = throw "used"; }) ]' \
    > "$BATS_TEST_TMPDIR/overlays.nix"
  nix_eval 'builtins.toJSON (builtins.mapAttrs (_: e: e.drvPath) (catalogOf entries))' \
    -I "nixpkgs-overlays=$BATS_TEST_TMPDIR/overlays.nix"
  assert_success
}

@test "a new version with the old hash does not build" {
  # With the old file in the store, nix takes it for the new version without asking the marketplace.
  run nix build --no-link --impure --expr "$(expr_of '(catalogOf entries)."haskell.haskell".src')"
  assert_success
  run nix build --no-link --impure --expr "$(expr_of '(catalogOf (entries // {
    "haskell.haskell" = entries."haskell.haskell" // { version = "9.9.9"; };
  }))."haskell.haskell"')"
  assert_failure
  local listed; listed="$(jq -r '."haskell.haskell".version' "$CATALOG")"
  assert_output --partial "expected haskell.haskell 9.9.9, the file is haskell.haskell $listed"
}

@test "unfree extensions still need allowUnfree" {
  nix_eval 'let
      strict = import f.inputs.nixpkgs { system = builtins.currentSystem; };
      refused = pkgs.lib.filterAttrs (_: e: !(builtins.tryEval e.drvPath).success) (f.lib.vscodeCatalog strict);
    in builtins.concatStringsSep "\n" (builtins.attrNames refused)'
  assert_success
  assert_output "anthropic.claude-code
fill-labs.dependi
jetbrains.goland-server
ms-vscode-remote.remote-containers
ms-vscode-remote.remote-ssh"
}

@test "a version that was not vetted is refused" {
  nix_eval '(catalogOf (entries // {
    "mkhl.direnv" = entries."mkhl.direnv" // { version = "0.0.1"; };
  }))."mkhl.direnv".outPath'
  assert_failure
  assert_regex "$stderr" 'mkhl.direnv is vetted at 0.0.1'
}

@test "removing an entry refuses the lists that use it" {
  nix_eval '(builtins.head (import "${f}/modules/editors/_vscode-sets.nix"
    (catalogOf (removeAttrs entries [ "golang.go" ]))).go).outPath'
  assert_failure
  assert_regex "$stderr" 'golang.go is not in modules/editors/vscode-catalog.json'
}

@test "nothing else in the repo takes extensions from elsewhere" {
  run git -C "$FLAKE_ROOT" grep -lE '(^|[^a-z-])vscode-extensions|[vV]scodeMarketplace|buildVscodeExtension' -- '*.nix'
  assert_output "modules/editors/_vscode-catalog.nix"
}

@test "the table in the docs matches the catalog" {
  cp "$FLAKE_ROOT/docs/vscode-catalog.md" "$BATS_TEST_TMPDIR/doc.md"
  "$FLAKE_ROOT/dev/vscode-catalog-table.sh" "$BATS_TEST_TMPDIR/doc.md"
  run diff "$FLAKE_ROOT/docs/vscode-catalog.md" "$BATS_TEST_TMPDIR/doc.md"
  assert_success
}

# The check script against a made-up marketplace: extension a.b, vetted at 1.0.0.
marketplace() {
  local day; day() { date -u -d "$1 days ago" +%Y-%m-%dT00:00:00Z; }
  jq -n --arg old "$(day 40)" --arg mid "$(day 20)" --arg new "$(day 3)" --argjson verified "${VERIFIED:-true}" '
    { results: [ { extensions: [ {
        publisher: { publisherName: "A", domain: "https://a.example", isDomainVerified: $verified },
        extensionName: "b",
        versions: [
          { version: "1.3.0", lastUpdated: $new },
          { version: "1.2.0", lastUpdated: $mid,
            properties: [ { key: "Microsoft.VisualStudio.Code.PreRelease", value: "true" } ] },
          { version: "1.1.0", lastUpdated: $mid },
          { version: "1.0.0", lastUpdated: $old }
        ] } ] } ] }' > "$BATS_TEST_TMPDIR/response.json"
  jq -n --arg v "$1" --arg d "$(date -u -d "$2 days ago" +%F)" --argjson more "${3:-null}" \
    '{ "a.b": ({ version: $v, released: $d, publisherDomain: "https://a.example", downloadsCode: "no" } + ($more // {})) }' \
    > "$BATS_TEST_TMPDIR/catalog.json"
}
check() { run "$CHECK" "$BATS_TEST_TMPDIR/catalog.json" "$BATS_TEST_TMPDIR/response.json"; }

@test "check: passes, and offers the newest stable release that is 14 days old" {
  marketplace 1.0.0 40
  check
  assert_success
  assert_output "a.b 1.0.0: 1.1.0 is available"
}

@test "check: refuses a release younger than 14 days" {
  marketplace 1.3.0 3
  check
  assert_failure
  assert_output "a.b 1.3.0: PROBLEM released less than 14 days ago"
}

@test "check: accepts a young release with a reason" {
  marketplace 1.3.0 3 '{ "early": { "version": "1.3.0", "why": "security fix" } }'
  check
  assert_success
  assert_output ""
}

@test "check: a reason covers only the version it names" {
  marketplace 1.3.0 3 '{ "early": { "version": "1.1.0", "why": "security fix" } }'
  check
  assert_failure
  assert_output "a.b 1.3.0: PROBLEM released less than 14 days ago"
}

@test "check: a reason for every version is written as such" {
  marketplace 1.3.0 3 '{ "early": { "version": "*", "why": "verified publisher" } }'
  check
  assert_success
}

@test "check: refuses a pre-release" {
  marketplace 1.2.0 20
  check
  assert_failure
  assert_output "a.b 1.2.0: PROBLEM this version is a pre-release"
}

# Replace the listed 1.0.0 by one build per platform: pairs of platform and age in days.
builds() {
  local rows=() day
  while [ $# -gt 0 ]; do
    day="$(date -u -d "$2 days ago" +%Y-%m-%dT00:00:00Z)"
    rows+=("$(jq -nc --arg p "$1" --arg d "$day" '{ version: "1.0.0", targetPlatform: $p, lastUpdated: $d }')")
    shift 2
  done
  edit_response ".results[0].extensions[0].versions = $(jq -sc . <<< "${rows[*]}")"
}
edit_response() {
  jq "$1" "$BATS_TEST_TMPDIR/response.json" > "$BATS_TEST_TMPDIR/r"
  mv "$BATS_TEST_TMPDIR/r" "$BATS_TEST_TMPDIR/response.json"
}

@test "check: passes when every platform we install on has a build" {
  marketplace 1.0.0 40
  builds win32-x64 40 linux-arm64 40 linux-x64 40 darwin-arm64 40
  check
  assert_success
  assert_output ""
}

@test "check: reports a build withdrawn for one platform" {
  marketplace 1.0.0 40
  builds win32-x64 40 linux-x64 40 darwin-arm64 40
  check
  assert_failure
  assert_output "a.b 1.0.0: PROBLEM no build for linux-arm64"
}

@test "check: reports a build uploaded again for one platform" {
  marketplace 1.0.0 40
  builds linux-arm64 40 linux-x64 40 darwin-arm64 3
  check
  assert_failure
  assert_line "a.b 1.0.0: PROBLEM released less than 14 days ago"
}

@test "check: prints no control characters from the marketplace" {
  marketplace 1.0.0 40
  edit_response '.results[0].extensions[0].versions[2].version = "1.1.0\u001b[2J\nx: PROBLEM y"'
  check
  refute_output --partial $'\e'
  assert_equal "${#lines[@]}" 1
}

@test "check: reports a withdrawn version" {
  marketplace 0.9.0 60
  check
  assert_failure
  assert_line "a.b 0.9.0: PROBLEM this version is not on the marketplace"
}

@test "check: reports an extension that is gone" {
  marketplace 1.0.0 40
  edit_response '.results[0].extensions = []'
  check
  assert_failure
  assert_output "a.b 1.0.0: PROBLEM not on the marketplace"
}

@test "check: reports a publisher that lost its verified domain, and a wrong date" {
  VERIFIED=false marketplace 1.0.0 41
  check
  assert_failure
  assert_line "a.b 1.0.0: PROBLEM publisher domain is unverified, listed as https://a.example"
  assert_line --partial "a.b 1.0.0: PROBLEM released"
}

@test "check: fails when the marketplace answers with an error" {
  marketplace 1.0.0 40
  echo '{ "message": "no" }' > "$BATS_TEST_TMPDIR/response.json"
  check
  assert_failure
  assert_output --partial 'unexpected answer from the marketplace'
}

@test "check: fails when the marketplace answers with nothing" {
  marketplace 1.0.0 40
  : > "$BATS_TEST_TMPDIR/response.json"
  check
  assert_failure
  assert_output --partial 'unexpected answer from the marketplace'
}
