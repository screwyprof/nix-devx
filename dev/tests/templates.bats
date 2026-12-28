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
# test what is already published.
init_template() {
  cd "$TEST_DIR"
  nix flake init -t "$FLAKE_ROOT#$1"
  sed -i.orig "s|github:screwyprof/nix-devx|git+file://$FLAKE_ROOT|" flake.nix
  grep -q "git+file://$FLAKE_ROOT" flake.nix
  nix flake lock --allow-dirty-locks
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

@test "claude initializes successfully" {
  init_template claude

  nix develop --command claude --version
  run nix develop --command true

  assert_success
  assert_output --partial 'Claude Code Development Environment'
}

@test "claude-unrestricted shell works" {
  cd "$TEST_DIR"

  nix develop "path:$FLAKE_ROOT?dir=shells/claude-unrestricted" --no-write-lock-file --command claude --version
  run nix develop "path:$FLAKE_ROOT?dir=shells/claude-unrestricted" --no-write-lock-file --command true

  assert_success
  assert_output --partial 'Claude Code Development Shell (unrestricted)'
}
