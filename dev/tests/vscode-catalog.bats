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

# Evaluate $1 with `f` (this flake), `pkgsFor system`, and `catalogOf entries` (the builder on another list).
nix_eval() {
  run --separate-stderr nix eval --raw --impure --expr "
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

@test "a consumer's overlay cannot replace an extension" {
  nix_eval 'let evil = pkgs.extend (_: prev: { vscode-extensions = throw "used"; vscode-utils = throw "used"; });
    in if (f.lib.vscodeExtensionsFor evil).rust == (f.lib.vscodeExtensionsFor pkgs).rust then "same" else "changed"'
  assert_success
  assert_output same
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
  run git -C "$FLAKE_ROOT" grep -lE 'vscode-extensions\.|extensionFromVscodeMarketplace|with .*vscode-extensions;' -- '*.nix'
  assert_output "modules/editors/_vscode-catalog.nix"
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
  marketplace 1.3.0 3 '{ "early": "security fix" }'
  check
  assert_success
  assert_output ""
}

@test "check: reports a withdrawn version" {
  marketplace 0.9.0 60
  check
  assert_failure
  assert_line "a.b 0.9.0: PROBLEM this version is not on the marketplace"
}

@test "check: reports an extension that is gone" {
  marketplace 1.0.0 40
  jq '.results[0].extensions = []' "$BATS_TEST_TMPDIR/response.json" > "$BATS_TEST_TMPDIR/r"
  mv "$BATS_TEST_TMPDIR/r" "$BATS_TEST_TMPDIR/response.json"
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
