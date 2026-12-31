# The ONE claude definition: package, settings and token loading. The `ai-claude` devShells and home-manager
# consumers (`flake.lib.mkClaude`) both build from it, so the two cannot drift.
{ nixpkgs-claude }:
{
  pkgs,
  # Evaluated against its own nixpkgs, see `package` in ./_claude.nix.
  package ?
    (import nixpkgs-claude {
      inherit (pkgs.stdenv.hostPlatform) system;
      config.allowUnfree = true;
      # Left out, an impure evaluation reads the user's own overlays.
      overlays = [ ];
    }).claude-code,
  # Read when `claude` STARTS. A string, never a nix path, nor "${./token}": either copies the token into
  # the store.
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
assert lib.assertMsg (tokenFile == null || !lib.hasPrefix builtins.storeDir tokenFile)
  "mkClaude: tokenFile points into the store, where every user may already be able to read the token. Replace the token, and give its path as a plain string";
pkgs.writeShellApplication {
  name = "claude";
  text = ''
    ${import ./_claude-settings.nix}
  ''
  + lib.optionalString (tokenFile != null) ''
    # Exported here, not by the shell, so only claude and its children see it.
    if [ -z "''${CLAUDE_CODE_OAUTH_TOKEN:-}" ] && [ -r "${tokenFile}" ] && [ -s "${tokenFile}" ]; then
      CLAUDE_CODE_OAUTH_TOKEN="$(<"${tokenFile}")"
      export CLAUDE_CODE_OAUTH_TOKEN
    fi

  ''
  + ''
    # Plugin hooks run `node`. Appended, so a project's own node stays first.
    PATH="$PATH:${pkgs.nodejs-slim}/bin" exec ${package}/bin/claude ${lib.optionalString skipPermissions "--dangerously-skip-permissions "}"$@"
  '';
}
