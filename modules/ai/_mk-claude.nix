# The ONE claude definition: package, settings and token loading. The `ai-claude` devShells and home-manager
# consumers (`flake.lib.mkClaude`) both build from it, so the two cannot drift.
{ nixpkgs-master }:
{
  pkgs,
  # Master runs ahead of the channel; evaluated against its own nixpkgs, see `package` in ./_claude.nix.
  package ?
    (import nixpkgs-master {
      inherit (pkgs.stdenv.hostPlatform) system;
      config.allowUnfree = true;
    }).claude-code,
  # Read when `claude` STARTS. A string, never a nix path: a path would copy the token into the store.
  # Shell-expanded, so `$HOME/…` works. A token already in the environment (devbox, a container) wins.
  tokenFile ? null,
  skipPermissions ? false,
}:
let
  inherit (pkgs) lib;
in
assert lib.assertMsg (
  tokenFile == null || builtins.isString tokenFile
) "mkClaude: tokenFile must be a string; a nix path would copy the token into the store";
pkgs.writeShellApplication {
  name = "claude";
  text = ''
    # SET-OR-NOT flags: any non-empty value, `0` included, turns them on, so "off" means leaving them out.
    export DISABLE_TELEMETRY=1
    export DISABLE_ERROR_REPORTING=1
    export DISABLE_AUTOUPDATER=1
    export DISABLE_INSTALLATION_CHECKS=1
    export CLAUDE_CODE_DISABLE_FEEDBACK_SURVEY=1
    export CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1
    export CLAUDE_CODE_IDE_SKIP_AUTO_INSTALL=1

  ''
  + lib.optionalString (tokenFile != null) ''
    # Exported here, not by the shell, so only claude and its children see it.
    if [ -z "''${CLAUDE_CODE_OAUTH_TOKEN:-}" ] && [ -r "${tokenFile}" ]; then
      CLAUDE_CODE_OAUTH_TOKEN="$(<"${tokenFile}")"
      export CLAUDE_CODE_OAUTH_TOKEN
    fi

  ''
  + ''
    # Plugin hooks run `node`. Appended, so a project's own node stays first.
    PATH="$PATH:${pkgs.nodejs-slim}/bin" exec ${package}/bin/claude ${lib.optionalString skipPermissions "--dangerously-skip-permissions "}"$@"
  '';
}
