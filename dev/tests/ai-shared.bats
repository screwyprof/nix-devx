#!/usr/bin/env bats
#
# Which shared skills and agents a project gets (modules/ai/_claude.nix), and placing them in a home
# (modules/ai/_home.nix). What is in the files: skills.bats and agents.bats.

bats_require_minimum_version 1.5.0

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert
  ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
}

# chosen <perSystem config> [<flake module>] -> the JSON of the skills and agents that a flake with this config chooses.
# languages-nix is not imported unless named, so that a language can be absent.
chosen() {
  nix eval --json --impure --expr "
    let
      f = builtins.getFlake \"git+file://$ROOT\";
      system = builtins.currentSystem;
      out = f.inputs.flake-parts.lib.mkFlake { inputs = f.inputs // { self = f; }; } {
        systems = [ system ];
        imports = with f.flakeModules; [ ai-claude languages-go languages-rust ${2:-} ];
        perSystem = { config, ... }: {
          legacyPackages.chosen = let on = f.inputs.nixpkgs.lib.filterAttrs (_: x: x.enable); in {
            skills = builtins.attrNames (on config.ai.skills);
            agents = builtins.attrNames (on config.ai.agents);
          };
          $1
        };
      };
    in out.legacyPackages.\${system}.chosen
  "
}

# home_files <home modules> -> the JSON of `home.file`, name to source. home-manager is not an input here, so the one
# option used is declared by hand.
home_files() {
  nix eval --json --impure --expr "
    let
      f = builtins.getFlake \"git+file://$ROOT\";
      inherit (f.inputs.nixpkgs) lib;
      file = lib.types.submodule { options.source = lib.mkOption { type = lib.types.path; }; };
    in lib.mapAttrs (_: x: \"\${x.source}\") (lib.evalModules { modules = [
      f.homeModules.ai
      { options.home.file = lib.mkOption { type = lib.types.attrsOf file; default = { }; }; }
      $1
    ]; }).config.home.file
  "
}

@test "an enabled language brings its skills, beside those every project gets" {
  run --separate-stderr chosen 'ai.claude.enable = true; languages.rust.enable = true;'
  assert_success
  assert_output '{"agents":["reviewer"],"skills":["audit","glazkov","rust-review","writing-docs"]}'
}

@test "several languages bring all their skills" {
  run --separate-stderr chosen 'ai.claude.enable = true; languages.nix.enable = true; languages.rust.enable = true;' \
    languages-nix
  assert_success
  assert_output '{"agents":["reviewer"],"skills":["audit","glazkov","nix-review","rust-review","writing-docs"]}'
}

@test "a language that is off, absent or without a skill brings none" {
  run --separate-stderr chosen 'ai.claude.enable = true; languages.go.enable = true;'
  assert_success
  assert_output '{"agents":["reviewer"],"skills":["audit","glazkov","writing-docs"]}'
}

@test "without Claude there are no skills or agents" {
  run --separate-stderr chosen 'languages.rust.enable = true;'
  assert_success
  assert_output '{"agents":[],"skills":[]}'
}

@test "a project adds or drops one without naming the others" {
  run --separate-stderr chosen 'languages.rust.enable = true;
    ai = { claude.enable = true; skills.nix-review.enable = true; skills.audit.enable = false; };'
  assert_success
  assert_output '{"agents":["reviewer"],"skills":["glazkov","nix-review","rust-review","writing-docs"]}'
}

@test "every shared skill and agent is an option, and a wrong name is refused" {
  local on=""
  for dir in "$ROOT"/modules/ai/skills/*/; do on+=" skills.$(basename "$dir").enable = true;"; done
  for file in "$ROOT"/modules/ai/agents/*.md; do on+=" agents.$(basename "$file" .md).enable = true;"; done
  run --separate-stderr home_files "{ ai = {$on }; }"
  assert_success
  run jq length <<< "$output"
  assert_output "$(grep -o 'enable' <<< "$on" | wc -l)"

  run home_files '{ ai.skills.rust-reviw.enable = true; }'
  assert_failure
  assert_output --partial "\`ai.skills.rust-reviw' does not exist"
}

@test "the home gets what any module turns on, where Claude looks for it" {
  run --separate-stderr home_files '{ ai.skills.audit.enable = true; ai.skills.rust-review.enable = false; }
    { ai = { skills.rust-review.enable = true; skills.audit.enable = true; agents.reviewer.enable = true; }; }'
  assert_success
  local files="$output"
  run jq -c keys <<< "$files"
  assert_output '[".claude/agents/reviewer.md",".claude/skills/audit",".claude/skills/rust-review"]'

  while IFS=$'\t' read -r target source; do
    run diff -r "$source" "$ROOT/modules/ai/${target#.claude/}"
    assert_success
  done < <(jq -r 'to_entries[] | [.key, .value] | @tsv' <<< "$files")
}

@test "a home that turns nothing on gets nothing" {
  run --separate-stderr home_files ''
  assert_success
  assert_output '{}'
}

# As when the home and the project that extends it lock different versions of this flake.
@test "a home can import the module from two versions of this flake" {
  run --separate-stderr home_files "(f.homeModules.ai // {
      imports = [ \"\${builtins.path { path = $ROOT/modules/ai; name = \"other\"; }}/_home.nix\" ]; })
    { ai.skills.audit.enable = true; }"
  assert_success
  run jq -c keys <<< "$output"
  assert_output '[".claude/skills/audit"]'
}
