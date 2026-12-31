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

# Without these lines the choice does nothing, and nothing says so.
@test "every session flake with Claude installs the shared skills and agents" {
  run grep -rl --include=flake.nix 'ai\.claude\.enable = true;' "$DEVBOX"
  assert_success

  for flake in "${lines[@]}"; do
    run cat "$flake"
    assert_line --regexp '^ *imports = \[ inputs\.nix-devx\.homeModules\.ai \];$'
    assert_line --regexp '^ *ai = \{ inherit \(config\.ai\) skills agents; \};$'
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

# enter_wp <command> -> its output in the wp-legacy shell, with the venv in $VENV_ROOT
enter_wp() {
  nix develop --no-update-lock-file "path:$DEVBOX/wp-legacy" --command bash -c "$1"
}

# The venv is in the durable workspace, the Python it points to in a store that gets collected.
@test "the wp-legacy shell repairs a venv whose Python is gone, and keeps its packages" {
  [ "$(nix eval --impure --raw --expr builtins.currentSystem)" = aarch64-linux ] || skip "the shell is aarch64-linux only"
  export VENV_ROOT="$BATS_TEST_TMPDIR"
  venv="$VENV_ROOT/.venv"
  run enter_wp 'command -v python3'
  assert_line "$venv/bin/python3"
  echo 'here = 1' > "$(echo "$venv"/lib/python3*/site-packages)/planted.py"

  # As `python3.N -m venv` leaves it: that name is the link into the store, and the others point to it.
  versioned="$(basename "$venv"/lib/python3.*)"
  ln -sfn "/nix/store/gone/bin/$versioned" "$venv/bin/$versioned"
  ln -sfn "$versioned" "$venv/bin/python3"
  ln -sfn "$versioned" "$venv/bin/python"
  sed -i 's|^home = .*|home = /nix/store/gone/bin|' "$venv/pyvenv.cfg"

  run enter_wp "command -v python3 && python3 -c 'import planted; print(planted.here)' && $versioned -c '' && pip --version"
  assert_success
  assert_line "$venv/bin/python3"
  assert_line 1
  assert_line --partial "from $venv/lib/"
  assert_line "creating $venv"
}

@test "the wp-legacy shell leaves a working venv alone, also one with another Python" {
  [ "$(nix eval --impure --raw --expr builtins.currentSystem)" = aarch64-linux ] || skip "the shell is aarch64-linux only"
  export VENV_ROOT="$BATS_TEST_TMPDIR"
  other="$(nix build --no-link --print-out-paths --inputs-from "$DEVBOX/.." nixpkgs#python312)"
  "$other/bin/python3" -m venv "$VENV_ROOT/.venv"
  before="$(cat "$VENV_ROOT/.venv/pyvenv.cfg")"

  run enter_wp 'python3 --version'
  assert_success
  assert_line --regexp '^Python 3\.12\.'
  assert_equal "$(cat "$VENV_ROOT/.venv/pyvenv.cfg")" "$before"
}

@test "the wp-legacy shell says when a new Python version hides the installed packages" {
  [ "$(nix eval --impure --raw --expr builtins.currentSystem)" = aarch64-linux ] || skip "the shell is aarch64-linux only"
  export VENV_ROOT="$BATS_TEST_TMPDIR"
  mkdir -p "$VENV_ROOT/.venv/bin" "$VENV_ROOT/.venv/lib/python3.1/site-packages"
  ln -s /nix/store/gone/bin/python3 "$VENV_ROOT/.venv/bin/python3"

  run enter_wp true
  assert_success
  assert_line --regexp "^creating $VENV_ROOT/.venv for Python 3\.[0-9]+; install your packages again$"
}
