#!/usr/bin/env bats
#
# The VS Code extensions dir this repo hands to a consumer.
#
# WHY THE MANIFEST IS ASSERTED, not just the extension dirs: `extensions.json` is a server-written INDEX,
# and the server rebuilds it only when ABSENT. Place a read-only directory without one and the server
# fails outright — `Unable to read file … extensions.json` — rather than degrading. Measured against
# code-server 1.129.1. So a packaged dir that lacks it is not "missing a nicety", it is broken.
#
# These call the flake LIB rather than the perSystem option, because a lib function is reachable with a
# plain `nix eval` and needs no consuming shell to exist first.

FLAKE_ROOT=""
if git rev-parse --show-toplevel >/dev/null 2>&1; then
  FLAKE_ROOT=$(git rev-parse --show-toplevel)
else
  SCRIPT_DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")" && pwd)"
  FLAKE_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"
fi

bats_require_minimum_version 1.5.0

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert
}

# Build the packaged dir for a fixed, minimal selection so the assertions do not move when the catalog
# gains a language.
build_dir() {
  nix build --no-link --print-out-paths --impure --expr "
    let
      f = builtins.getFlake \"git+file://$FLAKE_ROOT\";
      pkgs = import f.inputs.nixpkgs { system = builtins.currentSystem; config.allowUnfree = true; };
    in f.lib.vscodeServerExtensions { inherit pkgs;
         # MULTI-element deliberately: a one-element selection cannot detect a manifest built from a
         # SUBSET, which is the stale-manifest shape. Caught by mutation — `.nix` alone has one entry,
         # so truncating the manifest to its first element left all three tests green.
         exts = with (f.lib.vscodeExtensionsFor pkgs); nix ++ rust ++ haskell ++ scala ++ ocaml ++ typescript ++ astro; }
  " 2>&1
}

@test "the packaged dir carries a manifest, not just extension directories" {
  run build_dir
  assert_success
  local out="${lines[-1]}"

  assert [ -e "$out/share/vscode/extensions/extensions.json" ]
}

@test "every manifest entry names a directory that is actually present" {
  run build_dir
  assert_success
  local dir="${lines[-1]}/share/vscode/extensions"

  # Case-folds deliberately: the directory is `golang.Go` while the manifest says `golang.go`, and the
  # server resolves case-insensitively. Asserting exact case would fail on a truth about VS Code, not ours.
  # `comm -23` prints what is in the manifest but not on disk, so the output IS the missing list.
  run bash -c "
    comm -23 \
      <(jq -r '.[].identifier.id | ascii_downcase' '$dir/extensions.json' | sort -u) \
      <(ls -1 '$dir' | grep -vx extensions.json | tr '[:upper:]' '[:lower:]' | sort -u)
  "
  assert_success
  assert_output ""
}

@test "the manifest lists exactly what was declared — no more, no less" {
  run build_dir
  assert_success
  local dir="${lines[-1]}/share/vscode/extensions"

  # The property the manifest exists for: a REMOVAL must not linger. Comparing both ways is what catches a
  # manifest that is generated once and then reused across a changed selection. `diff` exits 0 only on
  # exact set equality, and on failure prints which side each stray entry came from.
  run bash -c "
    diff \
      <(jq -r '.[].identifier.id | ascii_downcase' '$dir/extensions.json' | sort -u) \
      <(ls -1 '$dir' | grep -vx extensions.json | tr '[:upper:]' '[:lower:]' | sort -u)
  "
  assert_success
}

@test "an extension that two modules add is listed once" {
  run --separate-stderr nix build --no-link --print-out-paths --impure --expr "
    let
      f = builtins.getFlake \"git+file://$FLAKE_ROOT\";
      pkgs = import f.inputs.nixpkgs { system = builtins.currentSystem; config.allowUnfree = true; };
      inherit (f.lib.vscodeExtensionsFor pkgs) nix;
    in f.lib.vscodeServerExtensions { inherit pkgs; exts = nix ++ nix; }
  "
  assert_success

  run jq -r '.[].identifier.id' "$output/share/vscode/extensions/extensions.json"
  assert_success
  assert [ "${#lines[@]}" -gt 0 ]
  assert_equal "$(sort <<< "$output" | uniq -d)" ""
}

# The home-manager module, with the home config in $1; prints the JSON of `home.file`. home-manager itself is not an
# input here, so its one option used is declared by hand.
home_files() {
  nix eval --json --impure --expr "
    let
      f = builtins.getFlake \"git+file://$FLAKE_ROOT\";
      pkgs = import f.inputs.nixpkgs { system = builtins.currentSystem; config.allowUnfree = true; };
      inherit (pkgs) lib;
      sets = f.lib.vscodeExtensionsFor pkgs;
      file = lib.types.submodule { options = {
        source = lib.mkOption { type = lib.types.str; default = \"\"; };
        text = lib.mkOption { type = lib.types.str; default = \"\"; };
      }; };
    in (lib.evalModules { modules = [
      f.homeModules.editors-vscode
      { options.home.file = lib.mkOption { type = lib.types.attrsOf file; default = { }; };
        config._module.args = { inherit pkgs; }; }
      $1
    ]; }).config.home.file
  "
}

@test "the home module joins every contributor's extensions into one packaged directory" {
  # Later modules come first in a merged list, and the path depends on the order.
  run --separate-stderr home_files '{ editors.vscode.extensions = with sets; scala ++ ocaml ++ typescript ++ astro; }
    { editors.vscode = { enable = true; extensions = with sets; nix ++ rust ++ haskell; }; }'
  assert_success
  local files="$output"
  # No settings were given, so no settings file.
  run jq -c keys <<< "$files"
  assert_output '[".vscode-server/extensions"]'
  run jq -r '.[".vscode-server/extensions"].source' <<< "$files"
  local placed="$output"

  run build_dir
  assert_success
  # BUILT above, so the directory exists: one level too high and the server would find no extensions.
  assert_equal "$placed" "${lines[-1]}/share/vscode/extensions"
  assert [ -e "$placed/extensions.json" ]
}

@test "the home module merges settings per key, and a project beats a default" {
  run --separate-stderr home_files '{ editors.vscode = { enable = true;
      settings = { "editor.fontSize" = lib.mkDefault 20; "a.b" = lib.mkDefault 1; }; }; }
    { editors.vscode.settings = f.lib.vscodeSettings.ocaml // { "a.b" = 2; }; }'
  assert_success
  run jq -S '{ files: keys, settings: (.[".vscode-server/data/Machine/settings.json"].text | fromjson) }' <<< "$output"
  assert_output "$(jq -S . <<< '{ "files": [".vscode-server/data/Machine/settings.json"],
    "settings": { "editor.fontSize": 20, "a.b": 2, "ocaml.sandbox": { "kind": "global" },
      "ocaml.dune.autoDetect": false } }')"
}

@test "a home can import the home module twice" {
  run --separate-stderr home_files 'f.homeModules.editors-vscode'
  assert_success
  assert_output "{}"
}

@test "the home module places nothing until it is enabled" {
  run --separate-stderr home_files '{ editors.vscode = { extensions = sets.nix; settings."a.b" = 1; }; }'
  assert_success
  assert_output "{}"
}

# What a shell with the perSystem config in $1 declares, through the real module: `ids`, one per line, or `settings`.
# Selection only: goland-server is ~295MB, so on a version bump build it by hand for all three platforms.
declared() {
  nix eval --raw --impure --expr "
    let
      f = builtins.getFlake \"git+file://$FLAKE_ROOT\";
      system = builtins.currentSystem;
      out = f.inputs.flake-parts.lib.mkFlake { inputs = f.inputs // { self = f; }; } {
        systems = [ system ];
        imports = [ f.flakeModules.editors-vscode ] ++ map (l: f.flakeModules.\"languages-\${l}\") [ \"go\" \"haskell\" \"nix\" \"rust\" \"scala\" \"ocaml\" ];
        perSystem = { config, pkgs, ... }: {
          _module.args.pkgs = import f.inputs.nixpkgs { inherit system; config.allowUnfree = true; };
          legacyPackages.packaged = config.editors.vscode.extensionsDir.drvPath;
          legacyPackages.expected = (f.lib.vscodeServerExtensions { inherit pkgs; exts = config.editors.vscode.extensions; }).drvPath;
          legacyPackages.ids = builtins.concatStringsSep \"\\n\" (map (e: e.vscodeExtUniqueId) config.editors.vscode.extensions);
          legacyPackages.settings = builtins.toJSON config.editors.vscode.settings;
          $2
        };
      };
    in out.legacyPackages.\${system}.$1
  "
}

@test "extensionsDir packages exactly the extensions the shell declares" {
  run --separate-stderr declared expected 'languages.go.enable = true;'
  assert_success
  local expected="$output"
  run --separate-stderr declared packaged 'languages.go.enable = true;'
  assert_success
  assert_output "$expected"
}

@test "Go brings the official extension by default" {
  run --separate-stderr declared ids 'languages.go.enable = true;'
  assert_success
  assert_output "mkhl.direnv
usernamehw.errorlens
golang.Go
ryanluker.vscode-coverage-gutters"
}

@test "choosing JetBrains replaces the official Go extension" {
  run --separate-stderr declared ids 'languages.go.enable = true; editors.vscode.go = "jetbrains";'
  assert_success
  assert_output "mkhl.direnv
usernamehw.errorlens
JetBrains.goland-server
ryanluker.vscode-coverage-gutters"
}

@test "JetBrains Go is refused without allowUnfree" {
  run nix eval --raw --impure --expr "
    let
      f = builtins.getFlake \"git+file://$FLAKE_ROOT\";
      pkgs = import f.inputs.nixpkgs { system = builtins.currentSystem; config.allowUnfree = false; };
    in (builtins.head (f.lib.vscodeExtensionsFor pkgs).goJetbrains).drvPath"
  assert_failure
  assert_output --partial goland-server
  assert_output --partial unfree
}

@test "several languages in one shell bring all their extensions" {
  run --separate-stderr declared ids 'languages = { haskell.enable = true; scala.enable = true; ocaml.enable = true; };'
  assert_success
  assert_output "mkhl.direnv
usernamehw.errorlens
haskell.haskell
haskell.language-haskell
ocamllabs.ocaml-platform
scalameta.metals
scala-lang.scala"
}

@test "an Astro site gets the TypeScript extensions and Astro's own" {
  run --separate-stderr nix eval --raw --impure --expr "
    let
      f = builtins.getFlake \"git+file://$FLAKE_ROOT\";
      sets = f.lib.vscodeExtensionsFor f.inputs.nixpkgs.legacyPackages.\${builtins.currentSystem};
    in builtins.concatStringsSep \"\\n\" (map (e: e.vscodeExtUniqueId) (sets.typescript ++ sets.astro))"
  assert_success
  assert_output "dbaeumer.vscode-eslint
esbenp.prettier-vscode
astro-build.astro-vscode"
}

# The settings JSON for perSystem config $1 must equal $2.
assert_settings() {
  run --separate-stderr declared settings "$1"
  assert_success
  run jq -S . <<< "$output"
  assert_output "$(jq -S . <<< "$2")"
}

# One language at a time, so a setting filed under the wrong one shows.
@test "each enabled language brings the settings its extension needs" {
  local off='editors.vscode.direnv.enable = false;'
  assert_settings "$off languages.nix.enable = true;" '{
    "[nix]": { "editor.defaultFormatter": "jnoortheen.nix-ide" },
    "nix.enableLanguageServer": true,
    "nix.serverSettings": { "nixd": { "formatting": { "command": ["nixfmt"] } } }
  }'
  assert_settings "$off languages.haskell.enable = true;" \
    '{ "haskell.serverExecutablePath": "haskell-language-server-wrapper", "haskell.manageHLS": "PATH",
      "haskell.upgradeGHCup": false }'
  assert_settings "$off languages.ocaml.enable = true;" \
    '{ "ocaml.sandbox": { "kind": "global" }, "ocaml.dune.autoDetect": false }'
  assert_settings "$off languages.scala.enable = true;" '{ "metals.customServerLauncher": "metals" }'
  assert_settings "$off languages.go.enable = true;" \
    '{ "go.toolsManagement.checkForUpdates": "off", "go.survey.prompt": false,
      "go.lintTool": "golangci-lint",
      "go.alternateTools": { "gopls": "gopls", "golangci-lint": "golangci-lint" } }'
  assert_settings "$off languages.rust.enable = true;" \
    '{ "[rust]": { "editor.defaultFormatter": "rust-lang.rust-analyzer" }, "rust-analyzer.check.command": "clippy",
      "rust-analyzer.server.path": "rust-analyzer" }'
}

@test "direnv's setting comes along with a language's" {
  assert_settings 'languages.ocaml.enable = true;' \
    '{ "direnv.restart.automatic": true, "ocaml.sandbox": { "kind": "global" },
      "ocaml.dune.autoDetect": false }'
}

@test "languages that are off bring no settings, beside one that is on or alone" {
  local off='editors.vscode.direnv.enable = false;'
  assert_settings "$off languages.nix.enable = false; languages.rust.enable = true;" \
    '{ "[rust]": { "editor.defaultFormatter": "rust-lang.rust-analyzer" }, "rust-analyzer.check.command": "clippy",
      "rust-analyzer.server.path": "rust-analyzer" }'
  run --separate-stderr declared settings "$off"
  assert_success
  assert_output "{}"
}
