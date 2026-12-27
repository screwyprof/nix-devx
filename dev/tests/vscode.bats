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

# The HOME FRAGMENT: the same packaged dir, wrapped as a home-manager module a consumer can be extended
# with. Asserted against the packaging above rather than restated, because the two drifting apart is the
# failure this pairing exists to prevent.
eval_fragment_source() {
  nix eval --raw --impure --expr "
    let
      f = builtins.getFlake \"git+file://$FLAKE_ROOT\";
      pkgs = import f.inputs.nixpkgs { system = builtins.currentSystem; config.allowUnfree = true; };
      m = f.lib.vscodeServerHomeModule { inherit pkgs;
            exts = with (f.lib.vscodeExtensionsFor pkgs); nix ++ rust ++ haskell ++ scala ++ ocaml ++ typescript ++ astro; };
    in m.home.file.\".vscode-server/extensions\".source
  " 2>&1
}

@test "the home fragment places the packaged dir, and places the same one" {
  run build_dir
  assert_success
  local packaged="${lines[-1]}"

  run eval_fragment_source
  assert_success

  # Equality, not "contains": a fragment pointing at a DIFFERENT env would still hold a plausible path.
  assert_equal "${lines[-1]}" "$packaged/share/vscode/extensions"
}

@test "what the fragment points at is a real directory carrying the manifest" {
  # BUILD, not just eval. `nix eval` resolves an output path without realising it, so the on-disk
  # assertions below would otherwise pass only because an earlier test in this file happened to build the
  # same derivation — green in file order, red under `--filter` or on a cold store.
  run build_dir
  assert_success

  run eval_fragment_source
  assert_success
  local placed="${lines[-1]}"

  # The subdir is the load-bearing half — `${env}` alone is one level too high and the server would find
  # no extensions at all. Asserting the string in the test above cannot catch that; existence can.
  assert [ -d "$placed" ]
  assert [ -e "$placed/extensions.json" ]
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
