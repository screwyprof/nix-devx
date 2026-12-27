#!/usr/bin/env bats
#
# VS Code itself: the app and the servers placed in homes are the releases in modules/editors/vscode-releases.json.

bats_require_minimum_version 1.5.0

root() { cd "$BATS_TEST_DIRNAME/../.." && pwd; }

# What Microsoft publishes, as files: `hash/<commit>-<artifact>`, `tag/<version>`, `date/<version>`, `latest`.
# The `curl` below answers from them.
setup_file() {
  FLAKE_ROOT="$(root)"
  export PUBLISHED="$BATS_FILE_TMPDIR/published" STUBS="$BATS_FILE_TMPDIR/bin"
  mkdir -p "$PUBLISHED"/{hash,tag,date} "$STUBS"

  local commit artifact hash version released
  while read -r commit artifact hash; do
    nix hash convert --hash-algo sha256 --to base16 "$hash" > "$PUBLISHED/hash/$commit-$artifact"
  done < <(
    jq -r '.[] | .commit as $c | .hashes | to_entries[] | "\($c) \(.key) \(.value)"' \
      "$FLAKE_ROOT/modules/editors/vscode-releases.json"
    nix eval --raw --impure --expr "
      let
        f = builtins.getFlake \"git+file://$FLAKE_ROOT\";
        line = system: artifact:
          let app = f.lib.vscode (import f.inputs.nixpkgs { inherit system; config.allowUnfree = true; });
          in \"\${app.rev} \${artifact} \${app.src.outputHash}\n\";
      in line \"aarch64-darwin\" \"darwin-arm64\" + line \"aarch64-linux\" \"linux-arm64\" + line \"x86_64-linux\" \"linux-x64\""
  )
  while read -r version commit released; do
    echo "$commit" > "$PUBLISHED/tag/$version"
    echo "$released" > "$PUBLISHED/date/$version"
  done < <(jq -r '.[] | "\(.version) \(.commit) \(.released)"' "$FLAKE_ROOT/modules/editors/vscode-releases.json")
  jq -r '.[0].version' "$FLAKE_ROOT/modules/editors/vscode-releases.json" > "$PUBLISHED/latest"

  cat > "$STUBS/curl" << 'EOF'
#!/usr/bin/env bash
url="${*: -1}"
case "$url" in
  https://update.code.visualstudio.com/commit:*/stable)
    name="${url#*commit:}"; name="${name%/stable}"
    cat "$PUBLISHED/hash/${name/\//-}" ;;
  https://update.code.visualstudio.com/api/update/darwin-arm64/stable/latest)
    jq -R '{ productVersion: . }' "$PUBLISHED/latest" ;;
  https://api.github.com/repos/microsoft/vscode/git/ref/tags/*)
    jq -R '{ object: { sha: . } }' "$PUBLISHED/tag/${url##*/}" ;;
  https://api.github.com/repos/microsoft/vscode/releases/tags/*)
    jq -R '{ published_at: "\(.)T06:35:07Z" }' "$PUBLISHED/date/${url##*/}" ;;
  *) echo "unexpected request: $url" >&2; exit 22 ;;
esac
EOF
  chmod +x "$STUBS/curl"
}

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert
  FLAKE_ROOT="$(root)"
  CHECK="$FLAKE_ROOT/dev/vscode-release.sh"
  RELEASES="$BATS_TEST_TMPDIR/releases.json"
  cp "$FLAKE_ROOT/modules/editors/vscode-releases.json" "$RELEASES"
  VERSION="$(jq -r '.[0].version' "$RELEASES")"
  COMMIT="$(jq -r '.[0].commit' "$RELEASES")"
}

expr_of() {
  printf '%s' "
    let
      f = builtins.getFlake \"git+file://$FLAKE_ROOT\";
      pkgsFor = system: import f.inputs.nixpkgs { inherit system; config.allowUnfree = true; };
      pkgs = pkgsFor builtins.currentSystem;
      releases = builtins.fromJSON (builtins.readFile \"\${f}/modules/editors/vscode-releases.json\");
      newest = builtins.head releases;
      release = releases: import \"\${f}/modules/editors/_vscode-release.nix\"
        { inherit (f.inputs) nixpkgs-vscode; inherit releases; };
    in $1"
}
nix_eval() {
  run --separate-stderr nix eval --raw --impure --expr "$(expr_of "$1")"
}

# Change the published facts, or the list, for one test.
publish() {
  [ -d "$BATS_TEST_TMPDIR/published" ] || cp -r "$PUBLISHED" "$BATS_TEST_TMPDIR/published"
  export PUBLISHED="$BATS_TEST_TMPDIR/published"
  echo "$2" > "$PUBLISHED/$1"
}
list() {
  jq "$@" "$RELEASES" > "$BATS_TEST_TMPDIR/changed.json"
  mv "$BATS_TEST_TMPDIR/changed.json" "$RELEASES"
}
check() {
  PATH="$STUBS:$PATH" run --separate-stderr "$CHECK" "$@" "$RELEASES"
}

@test "the app is the newest listed release on every platform" {
  nix_eval 'builtins.toJSON (map (system: { inherit (f.lib.vscode (pkgsFor system)) version rev; })
    [ "aarch64-darwin" "aarch64-linux" "x86_64-linux" ])'
  assert_success
  run jq -c unique <<< "$output"
  assert_output "[{\"rev\":\"$COMMIT\",\"version\":\"$VERSION\"}]"
}

@test "an app without a server beside it is refused" {
  nix_eval '((release (builtins.tail releases)).app pkgs).version'
  assert_failure
  assert [ "${stderr#*nix-devx: VS Code is pinned at*, but nixpkgs-vscode has "$VERSION"}" != "$stderr" ]
}

@test "a home gets the server and CLI of every listed release, where Remote-SSH looks" {
  nix_eval 'builtins.toJSON (f.lib.vscodeServerFiles pkgs)'
  assert_success
  local files="$output"
  run jq -r 'keys[]' <<< "$files"
  assert_output "$(jq -r '.[].commit | ".vscode-server/cli/servers/Stable-\(.)/server", ".vscode-server/code-\(.)"' \
    "$RELEASES" | LC_ALL=C sort)"
  # Without it home-manager refuses a home that VS Code has connected to before.
  run jq -c 'map(.force) | unique' <<< "$files"
  assert_output '[true]'

  run nix build --no-link --impure --expr "$(expr_of 'map (e: e.source) (builtins.attrValues (f.lib.vscodeServerFiles pkgs))')"
  assert_success
  local commit
  for commit in $(jq -r '.[].commit' "$RELEASES"); do
    run jq -r .commit "$(jq -r --arg c "$commit" '.[".vscode-server/cli/servers/Stable-\($c)/server"].source' <<< "$files")/product.json"
    assert_output "$commit"
    run env HOME="$BATS_TEST_TMPDIR" "$(jq -r --arg c "$commit" '.[".vscode-server/code-\($c)"].source' <<< "$files")" --version
    assert_output --partial "$commit"
  done
}

@test "a new release with an old hash does not build" {
  # With the old file in the store, nix takes it for the new release without asking Microsoft.
  local commit=0000000000000000000000000000000000000000
  run nix build --no-link --impure --expr "$(expr_of 'map (e: e.source.src) (builtins.attrValues (f.lib.vscodeServerFiles pkgs))')"
  assert_success
  local stale='((release [ (newest // { commit = "'$commit'"; }) ]).serverFiles pkgs)'
  run nix build --no-link --impure --expr "$(expr_of "$stale.\".vscode-server/cli/servers/Stable-$commit/server\".source")"
  assert_failure
  assert_output --partial "expected the VS Code server $commit, the file has $COMMIT"
  run nix build --no-link --impure --expr "$(expr_of "$stale.\".vscode-server/code-$commit\".source")"
  assert_failure
  assert_output --partial "expected the VS Code CLI $commit, the file is"
}

@test "a consumer's overlay changes neither the app nor the server" {
  nix_eval 'let
      evil = pkgs.extend (_: _: { vscode = throw "used"; fetchurl = throw "used"; runCommand = throw "used"; });
      paths = p: map (e: e.source.outPath) (builtins.attrValues (f.lib.vscodeServerFiles p)) ++ [ (f.lib.vscode p).outPath ];
    in if paths evil == paths pkgs then "same" else "changed"'
  assert_success
  assert_output same
}

@test "the app needs the consumer to allow unfree, in any of the ways nixpkgs has" {
  app_with() {
    nix_eval "(f.lib.vscode (import f.inputs.nixpkgs { system = builtins.currentSystem; config = $1; })).outPath"
  }
  local config
  for config in '{ }' '{ allowUnfreePackages = [ "other" ]; }'; do
    app_with "$config"
    assert_failure
    assert [ "${stderr#*unfree}" != "$stderr" ]
  done
  for config in '{ allowUnfreePackages = [ "vscode" ]; }' '{ allowUnfreePredicate = p: p.pname == "vscode"; }' \
    '{ allowlistedLicenses = [ pkgs.lib.licenses.unfree ]; }' '{ whitelistedLicenses = [ pkgs.lib.licenses.unfree ]; }'; do
    app_with "$config"
    assert_success
    assert_output --regexp "^/nix/store/.*-vscode-$VERSION\$"
  done
}

@test "check: passes when everything is as published" {
  list '.[0].early = "a reason"'
  check
  assert_success
  assert_line --partial "VS Code $VERSION: released "
}

@test "check: reports a server, a CLI or an app that is not Microsoft's" {
  local other; other="$(printf 'f%.0s' {1..64})"
  local artifact
  for artifact in server-linux-arm64 cli-alpine-x64; do
    publish "hash/$COMMIT-$artifact" "$other"
    check
    assert_failure
    assert_line "VS Code $VERSION: PROBLEM $artifact is not Microsoft's"
  done
  publish "hash/$COMMIT-darwin-arm64" "$other"
  check
  assert_failure
  assert_line "VS Code $VERSION: PROBLEM the darwin-arm64 app in nixpkgs-vscode is not Microsoft's"
}

@test "check: checks the release before the newest too" {
  local previous; previous="$(jq -r '.[1].version' "$RELEASES")"
  publish "tag/$previous" somewhere-else
  check
  assert_failure
  assert_line --partial "VS Code $previous: PROBLEM the tag on GitHub is somewhere-else"
}

@test "check: reports a wrong date" {
  list '.[0].released = "2020-01-01"'
  check
  assert_failure
  assert_line --partial "VS Code $VERSION: PROBLEM released $(cat "$PUBLISHED/date/$VERSION"), listed otherwise"
}

@test "check: refuses a release younger than 14 days, unless there is a reason" {
  local today; today="$(date -u +%F)"
  publish "date/$VERSION" "$today"
  list --arg d "$today" '.[0].released = $d | del(.[0].early)'
  check
  assert_failure
  assert_line "VS Code $VERSION: PROBLEM released less than 14 days ago"

  list '.[0].early = "a reason"'
  check
  assert_success
}

@test "check: reports nixpkgs-vscode moved without pinning" {
  list '.[1:]'
  check
  assert_failure
  assert_line "VS Code $VERSION: PROBLEM nixpkgs-vscode has it, but it is not the first release listed"
}

@test "check: names a newer release" {
  publish latest 9.9.9
  list '.[0].early = "a reason"'
  check
  assert_success
  assert_line "VS Code 9.9.9 is available"
}

@test "check: fails when Microsoft does not answer" {
  publish "hash/$COMMIT-server-linux-x64" "not a checksum"
  check
  assert_failure
  assert [ "${stderr#*no checksum published for server-linux-x64}" != "$stderr" ]
}

@test "pin: writes what nixpkgs-vscode has, and keeps only the release before it" {
  local expected; expected="$(jq -S '[.[0] | del(.early)] + [{ version: "0.0.2" }]' "$RELEASES")"
  echo '[{ "version": "0.0.2" }, { "version": "0.0.1" }]' > "$RELEASES"
  check --pin
  assert_success
  run jq -S . "$RELEASES"
  assert_output "$expected"
}

@test "pin: starts an empty list" {
  echo '[]' > "$RELEASES"
  check --pin
  assert_success
  run jq -c 'map(.version)' "$RELEASES"
  assert_output "[\"$VERSION\"]"
}

@test "pin: changes nothing when the release is already pinned" {
  check --pin
  assert_success
  assert_output "VS Code $VERSION is already pinned"
  run diff "$RELEASES" "$FLAKE_ROOT/modules/editors/vscode-releases.json"
  assert_success
}
