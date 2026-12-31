#!/usr/bin/env bats
# Integration tests for nix-devx templates

# Find flake root (git repo root or script parent dir)
FLAKE_ROOT=""
if git rev-parse --show-toplevel >/dev/null 2>&1; then
  FLAKE_ROOT=$(git rev-parse --show-toplevel)
else
  # Fall back to script location if not in git
  SCRIPT_DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")" && pwd)"
  FLAKE_ROOT="$(dirname "$(dirname "$SCRIPT_DIR")")"
fi

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  # Create temporary directory for each test
  TEST_DIR=$(mktemp -d -t nix-devx-test-XXXXXX)
  export TEST_DIR
}

teardown() {
  # Clean up temporary directory
  if [ -n "$TEST_DIR" ] && [ -d "$TEST_DIR" ]; then
    rm -rf "$TEST_DIR"
  fi
}

# A project made from the template, using THIS tree's nix-devx. The template itself points at GitHub, which would
# test what is already published. The other inputs are the ones locked in dev/: finding the newest takes GitHub's API,
# which allows 60 requests an hour. An input that dev/ lacks still does, so lock it there too.
init_template() {
  cd "$TEST_DIR"
  nix flake init -t "$FLAKE_ROOT#$1"
  sed -i.orig "s|github:screwyprof/nix-devx|git+file://$FLAKE_ROOT|" flake.nix
  grep -q "git+file://$FLAKE_ROOT" flake.nix
  lock_from_dev
}

lock_from_dev() {
  local locked=()
  while read -r name url; do
    locked+=(--override-input "$name" "$url")
  done < <(jq -r '.nodes as $n | $n.root.inputs | to_entries[]
    | "\(.key) \($n[.value].locked | "github:\(.owner)/\(.repo)/\(.rev)")"' "$FLAKE_ROOT/dev/flake.lock")
  assert [ "${#locked[@]}" -gt 0 ]
  nix flake lock --allow-dirty-locks "${locked[@]}"
}

@test "go initializes successfully" {
  init_template go

  nix develop --command go version
  nix develop --command golangci-lint version
  run nix develop --command true
 
  assert_success
  assert_output --partial 'Go development environment'
}

@test "rust initializes successfully" {
  init_template rust

  nix develop --command rustc --version
  nix develop --command cargo version
  nix develop --command cargo llvm-cov --version
  run nix develop --command true

  assert_success
  assert_output --partial 'Rust development environment'
}

@test "nix initializes successfully" {
  init_template nix

  nix develop --command statix --help
  nix develop --command deadnix --version
  run nix develop --command true

  assert_success
  assert_output --partial 'Nix development environment'
}

# A project from the template, as a git repository whose shell has been entered once.
init_template_repo() {
  init_template "$1"
  rm flake.nix.orig
  git init -q
  git config user.name test
  git config user.email test@example.invalid
  git add -A
  nix develop --command true
}

# Commits everything and expects the hook named $1 to refuse it.
assert_commit_refused_by() {
  git add -A
  run nix develop --command git commit -m bad
  assert_failure
  assert_output --regexp "$1\\.+Failed"
  run git rev-parse --verify HEAD
  assert_failure
  run git ls-files .pre-commit-config.yaml
  assert_output ""
}

@test "go template refuses a commit that fails its hooks" {
  init_template_repo go
  printf 'module example.invalid/x\n\ngo 1.26\n' > go.mod
  printf 'package main\n\nfunc main() { undefined() }\n' > main.go

  assert_commit_refused_by golangci-lint
}

@test "rust template refuses a commit that fails its hooks" {
  init_template_repo rust
  mkdir src
  printf '[package]\nname = "x"\nversion = "0.1.0"\nedition = "2024"\n' > Cargo.toml
  printf 'fn  main( ) {  }\n' > src/main.rs

  assert_commit_refused_by 'cargo fmt'
}

@test "nix template refuses a commit that fails its hooks" {
  init_template_repo nix
  printf 'x: {a=1;}\n' > bad.nix

  assert_commit_refused_by nixfmt
}

# The hook as git would run it from an editor: outside the dev shell, with nothing but git on PATH.
@test "the rust hooks bring their own tools" {
  init_template_repo rust
  mkdir src
  printf '[package]\nname = "x"\nversion = "0.1.0"\nedition = "2024"\n' > Cargo.toml
  printf 'fn main() {}\n' > src/main.rs
  printf 'fn main() {}\n' > build.rs # needs a linker, also for clippy
  only="$TEST_DIR/bin"
  mkdir "$only"
  ln -s "$(command -v git)" "$only"
  hooks="$(grep -oE '/nix/store/[^"]+-(cargo-fmt|clippy)-hook' .pre-commit-config.yaml)"
  assert_equal "$(wc -l <<< "$hooks")" 2

  for hook in $hooks; do
    run env -i HOME="$TEST_DIR" PATH="$only" "$hook"
    assert_success
  done

  printf 'fn  main( ) {  }\n' > src/main.rs
  run env -i HOME="$TEST_DIR" PATH="$only" "$(grep cargo-fmt <<< "$hooks")"
  assert_failure
  assert_output --partial 'Diff in'
}

# The sandbox of `nix flake check` has no network, so nothing there may need the project's dependencies.
go_project_with_dependency() {
  printf 'module example.invalid/x\n\ngo 1.26\n\nrequire github.com/google/uuid v1.6.0\n' > go.mod
  printf 'package main\n\nimport "github.com/google/uuid"\n\nfunc main() { println(uuid.NewString()) }\n' > main.go
  printf 'github.com/google/uuid v1.6.0 h1:NIvaJDMOsjHA8n1jAhLSgzrAzy1Hgr+hNrb57e+94F0=\n' > go.sum
  printf 'github.com/google/uuid v1.6.0/go.mod h1:TIyPZe4MgqvfeYDBFedMoGGpEw/LqOeaOT+nhxU+yHo=\n' >> go.sum
}

@test "a go project with a dependency passes nix flake check" {
  init_template_repo go
  go_project_with_dependency
  git add -A

  run nix flake check
  assert_success
}

@test "a rust project with a dependency passes nix flake check" {
  init_template_repo rust
  mkdir src
  printf '[package]\nname = "x"\nversion = "0.1.0"\nedition = "2024"\n\n[dependencies]\nitoa = "1"\n' > Cargo.toml
  printf 'fn main() {}\n' > src/main.rs
  git add -A

  run nix flake check
  assert_success
}

@test "a go project with a dependency and formatters passes nix flake check" {
  cd "$TEST_DIR"
  system="$(nix eval --impure --raw --expr builtins.currentSystem)"
  cat > flake.nix <<NIX
{
  inputs.nix-devx.url = "git+file://$FLAKE_ROOT";
  inputs.nixpkgs.follows = "nix-devx/nixpkgs";
  inputs.flake-parts.follows = "nix-devx/flake-parts";
  inputs.treefmt-nix.url = "github:numtide/treefmt-nix";
  inputs.treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";
  outputs = inputs: inputs.flake-parts.lib.mkFlake { inherit inputs; } {
    systems = [ "$system" ];
    imports = [ inputs.treefmt-nix.flakeModule inputs.nix-devx.flakeModules.languages-go ];
    perSystem.languages.go = { enable = true; formatters = true; };
  };
}
NIX
  lock_from_dev
  printf 'version: "2"\nformatters:\n  enable: [golines]\n  settings: { golines: { max-len: 60 } }\n' > .golangci.yml
  go_project_with_dependency
  git init -q
  git add -A
  run nix build --no-link ".#checks.$system.treefmt"
  assert_success

  # It still formats: golines splits a long line, which gofumpt does not.
  printf 'package main\n\nfunc main() {\n\tprintln("%s", "%s", "%s")\n}\n' \
    aaaaaaaaaaaaaaaaaaaa bbbbbbbbbbbbbbbbbbbb cccccccccccccccccccc > main.go
  git add -A
  run nix build --no-link ".#checks.$system.treefmt"
  assert_failure
  nix fmt
  run cat main.go
  assert_line --regexp '^[[:space:]]+"bbbbbbbbbbbbbbbbbbbb",$'
}

@test "nix flake check refuses a nix project that its hooks refuse" {
  init_template_repo nix
  printf 'x: {a=1;}\n' > bad.nix
  git add -A

  run nix flake check
  assert_failure
  assert_output --partial nixfmt
}

@test "claude initializes successfully" {
  init_template claude

  nix develop --command claude --version
  run nix develop --command true

  assert_success
  assert_output --partial 'Claude Code Development Environment'
}

@test "no template needs a file from outside its own folder" {
  outside="$(nix eval --json "$FLAKE_ROOT#templates" --apply 'builtins.mapAttrs (_: t:
    builtins.filter (url: builtins.match "(path:|[./]).*" url != null)
      (map (i: i.url or "") (builtins.attrValues (import "${t.path}/flake.nix").inputs)))')"
  run jq -c 'with_entries(select(.value != []))' <<< "$outside"
  assert_output "{}"
}

@test "claude-unrestricted shell works" {
  cd "$TEST_DIR"

  nix develop "path:$FLAKE_ROOT?dir=shells/claude-unrestricted" --no-write-lock-file --command claude --version
  run nix develop "path:$FLAKE_ROOT?dir=shells/claude-unrestricted" --no-write-lock-file --command true

  assert_success
  assert_output --partial 'Claude Code Development Shell (unrestricted)'
}
