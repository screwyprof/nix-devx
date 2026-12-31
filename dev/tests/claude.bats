#!/usr/bin/env bats

# `lib.mkClaude` is the one claude definition, so its contract is tested against a fake `claude` that prints
# what it was given — no unfree download, no network.

setup() {
  bats_load_library bats-support
  bats_load_library bats-assert

  FLAKE_ROOT="$(cd "$BATS_TEST_DIRNAME/../.." && pwd)"
  TOKEN_FILE="$BATS_TEST_TMPDIR/token"
  echo "from-file" > "$TOKEN_FILE"
  cat > "$BATS_TEST_TMPDIR/fake-claude" <<'SH'
echo "token=${CLAUDE_CODE_OAUTH_TOKEN-unset} telemetry=${DISABLE_TELEMETRY-unset} args=$*"
SH
  unset CLAUDE_CODE_OAUTH_TOKEN DISABLE_TELEMETRY
}

# mk_claude <extra mkClaude args> -> path of the built wrapper
mk_claude() {
  nix build --impure --no-link --print-out-paths --expr "
    let
      flake = builtins.getFlake \"git+file://$FLAKE_ROOT\";
      pkgs = import flake.inputs.nixpkgs { };
    in
    flake.lib.mkClaude {
      inherit pkgs;
      package = pkgs.writeShellScriptBin \"claude\" (builtins.readFile $BATS_TEST_TMPDIR/fake-claude);
      $1
    }"
}

@test "mkClaude reads the token file at run time" {
  claude="$(mk_claude "tokenFile = \"$TOKEN_FILE\";")/bin/claude"

  run "$claude" hi
  assert_output "token=from-file telemetry=1 args=hi"

  echo "rotated" > "$TOKEN_FILE"
  run "$claude" hi
  assert_output "token=rotated telemetry=1 args=hi"
}

@test "mkClaude refuses a token file that would end up in the store, and says when it already has" {
  run mk_claude "tokenFile = $TOKEN_FILE;"
  assert_failure
  assert_output --partial 'error: mkClaude: tokenFile must be a string'

  # Nix copies this one before anything can refuse it.
  run mk_claude "tokenFile = \"\${$TOKEN_FILE}\";"
  assert_failure
  assert_output --partial 'every user may already be able to read the token. Replace the token'
}

# agenix names its directory on macOS with such a command.
@test "mkClaude takes a token file whose path a program from the store prints" {
  claude="$(mk_claude "tokenFile = \"\$(\${pkgs.coreutils}/bin/echo $TOKEN_FILE)\";")/bin/claude"

  run "$claude" hi
  assert_output "token=from-file telemetry=1 args=hi"
}

@test "mkClaude prefers a token already in the environment" {
  claude="$(mk_claude "tokenFile = \"$TOKEN_FILE\";")/bin/claude"

  CLAUDE_CODE_OAUTH_TOKEN=from-env run "$claude"
  assert_output "token=from-env telemetry=1 args="
}

@test "mkClaude leaves the token unset when the file is missing or not configured" {
  run "$(mk_claude "tokenFile = \"$TOKEN_FILE.missing\";")/bin/claude"
  assert_output "token=unset telemetry=1 args="

  run "$(mk_claude "")/bin/claude"
  assert_output "token=unset telemetry=1 args="
}

@test "mkClaude skips permissions only when asked" {
  run "$(mk_claude "skipPermissions = true;")/bin/claude" hi
  assert_output "token=unset telemetry=1 args=--dangerously-skip-permissions hi"
}

@test "mkClaude ignores an empty or unreadable token file" {
  claude="$(mk_claude "tokenFile = \"$TOKEN_FILE\";")/bin/claude"

  : > "$TOKEN_FILE"
  run "$claude"
  assert_output "token=unset telemetry=1 args="

  echo "secret" > "$TOKEN_FILE"
  chmod 000 "$TOKEN_FILE"
  run "$claude"
  assert_output "token=unset telemetry=1 args="
}

# The VS Code extension runs its own bundled claude, not the wrapper, so the shell must carry the settings too.
@test "the claude devShell exports the same settings as the wrapper" {
  settings() { grep -oE 'export (DISABLE|CLAUDE_CODE)_[A-Z_]+=1' | sort; }

  wrapper="$(settings < "$(mk_claude "")/bin/claude")"
  hook="$(nix eval --raw "path:$FLAKE_ROOT?dir=shells/claude#devShells.$(nix eval --impure --raw --expr builtins.currentSystem).default.shellHook" --no-write-lock-file | settings)"

  assert [ -n "$wrapper" ]
  assert_equal "$hook" "$wrapper"
}

@test "a user's own overlays do not change the pinned claude" {
  mkdir -p "$BATS_TEST_TMPDIR/home/.config/nixpkgs/overlays"
  echo 'final: prev: { claude-code = throw "the overlay of the user"; }' \
    > "$BATS_TEST_TMPDIR/home/.config/nixpkgs/overlays/claude.nix"
  export HOME="$BATS_TEST_TMPDIR/home"

  # The overlay is one that nix finds.
  run nix eval --impure --raw --expr \
    "(import (builtins.getFlake \"git+file://$FLAKE_ROOT\").inputs.nixpkgs-claude { config.allowUnfree = true; }).claude-code.name"
  assert_failure
  assert_output --partial 'the overlay of the user'

  run nix eval --impure --raw --expr "
    let flake = builtins.getFlake \"git+file://$FLAKE_ROOT\";
    in (flake.lib.mkClaude { pkgs = flake.inputs.nixpkgs.legacyPackages.\${builtins.currentSystem}; }).drvPath"
  assert_success

  system="$(nix eval --impure --raw --expr builtins.currentSystem)"
  run nix eval --impure --raw "path:$FLAKE_ROOT?dir=shells/claude#devShells.$system.default.drvPath" --no-write-lock-file
  assert_success
}
