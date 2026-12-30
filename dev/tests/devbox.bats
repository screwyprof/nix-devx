#!/usr/bin/env bats

# --no-update-lock-file: a lock that does not match its flake.nix fails instead of being resolved in memory.
#
# What devbox reads from every session flake under devbox/: a shell, and a home that IS a derivation. Evaluated
# only: the homes are aarch64-linux.

bats_require_minimum_version 1.5.0

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert
  DEVBOX="$(cd "$BATS_TEST_DIRNAME/../../devbox" && pwd)"
}

# .drvPath, not .name: a shell has its name even when one of its packages is broken.
drv_path() {
  nix eval --no-update-lock-file --raw "path:$DEVBOX/$1#$2.drvPath"
}

@test "every session flake has a shell and an activatable home" {
  flakes=("$DEVBOX"/*/flake.nix "$DEVBOX"/templates/*/flake.nix)
  assert [ -e "${flakes[0]}" ]

  for flake in "${flakes[@]}"; do
    name="${flake#"$DEVBOX/"}"
    name="${name%/flake.nix}"
    run --separate-stderr drv_path "$name" devShells.aarch64-linux.default
    assert_success
    assert_output --partial -nix-shell.drv
    run --separate-stderr drv_path "$name" devbox.aarch64-linux.home
    assert_success
    assert_output --partial -home-manager-generation.drv
  done
}

@test "all session flakes share one lock" {
  locks=("$DEVBOX"/*/flake.lock "$DEVBOX"/templates/*/flake.lock)
  assert [ -e "${locks[1]}" ]

  for lock in "${locks[@]}"; do
    run cmp "${locks[0]}" "$lock"
    assert_success
  done
}

# Nothing else notices a missing one: the home evaluates, builds, and gets a dangling link. Looked up in the nix-devx
# the lock names, not in this tree. Any lock will do, they are all the same.
@test "every skill and agent a session flake installs is in the locked nix-devx" {
  locked="$(nix eval --impure --raw --expr "(builtins.getFlake \"path:$DEVBOX/devbox\").inputs.nix-devx.outPath")"
  assert [ -d "$locked" ]
  run grep -rhoP --include=flake.nix '\$\{inputs\.nix-devx\}/\K(skills|agents)/[^"]+' "$DEVBOX"
  assert_success
  for path in "${lines[@]}"; do
    case "$path" in
      skills/*) assert [ -f "$locked/$path/SKILL.md" ] ;;
      agents/*) assert [ -f "$locked/$path" ] ;;
    esac
  done
}

# session <template> -> a session flake made from it, in the current directory
session() {
  [ "$(uname)" = Linux ] || skip "a session flake is for Linux only"
  cd "$BATS_TEST_TMPDIR"
  nix flake init -t "path:$DEVBOX#$1"
}

@test "the go template gives a Go 1.27 session" {
  session go
  run nix develop --ignore-environment --keep HOME --no-update-lock-file --command go version
  assert_success
  assert_output --partial 'go version go1.27.'
}

@test "the rust template gives a Rust session" {
  session rust
  run nix develop --ignore-environment --keep HOME --no-update-lock-file --command cargo --version
  assert_success
  assert_output --partial 'cargo 1.'
}
