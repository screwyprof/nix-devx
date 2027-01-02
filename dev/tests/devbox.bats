#!/usr/bin/env bats

# --no-update-lock-file: a lock that does not match its flake.nix fails instead of being resolved in memory.
#
# What devbox reads from every session flake under devbox/: a shell, and from the few that run services a home that IS
# a derivation. Evaluated only: both are aarch64-linux.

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

# These run services, which only a home can hold so far. They still extend the operator's.
WITH_HOME=(ci-runner devbox-agentic)

has_home() { [[ " ${WITH_HOME[*]} " == *" $1 "* ]]; }

# names -> every session flake, as a path under devbox/
names() {
  local flake
  for flake in "$DEVBOX"/*/flake.nix "$DEVBOX"/templates/*/flake.nix; do
    flake="${flake#"$DEVBOX/"}"
    echo "${flake%/flake.nix}"
  done
}

@test "every session flake has a shell" {
  for name in $(names); do
    run --separate-stderr drv_path "$name" devShells.aarch64-linux.default
    assert_success
    assert_output --partial -nix-shell.drv
  done
}

@test "a session flake that runs services has an activatable home" {
  for name in "${WITH_HOME[@]}"; do
    run --separate-stderr drv_path "$name" devbox.aarch64-linux.home
    assert_success
    assert_output --partial -home-manager-generation.drv
  done
}

# A home of its own would take the place of the operator's. The extensions, settings, skills and agents come with the
# shell, and without the session module nothing says they are missing.
@test "every other session flake leaves the home to the operator and places its files itself" {
  for name in $(names); do
    has_home "$name" && continue
    run drv_path "$name" devbox.aarch64-linux.home
    assert_failure
    assert_output --partial 'does not provide attribute'
    run --separate-stderr nix eval --no-update-lock-file --raw \
      "path:$DEVBOX/$name#devShells.aarch64-linux.default.shellHook"
    assert_success
    assert_output --partial /bin/place-project-files
    # Without an editor the session module places no extensions or settings, and says nothing.
    run cat "$DEVBOX/$name/flake.nix"
    assert_line --regexp '^ *inputs\.nix-devx\.flakeModules\.editors-vscode$'
    run jq -e '.nodes.root.inputs | has("operator")' "$DEVBOX/$name/flake.lock"
    assert_output false
  done
}

# One lock for those with a home and one for the others, which have fewer inputs. Both with the same tools.
@test "session flakes share their locks" {
  with="$DEVBOX/${WITH_HOME[0]}/flake.lock"
  without="$DEVBOX/templates/nix/flake.lock"
  for name in $(names); do
    if has_home "$name"; then shared=$with; else shared=$without; fi
    run cmp "$shared" "$DEVBOX/$name/flake.lock"
    assert_success
  done
  for input in nixpkgs flake-parts nix-devx nixpkgs-claude nixpkgs-vscode; do
    assert_equal "$(jq -r ".nodes[\"$input\"].locked.rev" "$with")" "$(jq -r ".nodes[\"$input\"].locked.rev" "$without")"
  done
}

# Without these lines the choice does nothing, and nothing says so.
@test "a session flake with a home and Claude installs the shared skills and agents" {
  found=0
  for name in "${WITH_HOME[@]}"; do
    run cat "$DEVBOX/$name/flake.nix"
    [[ "$output" == *"ai.claude.enable = true;"* ]] || continue
    found=1
    assert_line --regexp '^ *imports = \[ inputs\.nix-devx\.homeModules\.ai \];$'
    assert_line --regexp '^ *ai = \{ inherit \(config\.ai\) skills agents; \};$'
  done
  assert_equal "$found" 1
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
