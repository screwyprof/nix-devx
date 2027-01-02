# Applied with nix-devx's OWN `nixpkgs-claude` (see flake-modules.nix), so the default claude-code is the pinned one
# whichever flake imports this module. `_`-prefixed so import-tree does not load it raw.
{ nixpkgs-claude }:
{ lib, flake-parts-lib, ... }:
let
  inherit (lib)
    mkEnableOption
    mkIf
    mkOption
    types
    ;

  mkClaude = import ./_mk-claude.nix { inherit nixpkgs-claude; };
  shared = import ./_shared.nix { inherit lib; };

  # The skills a language brings. Here and not in the language modules, for the reason in ../editors/_vscode.nix.
  languageOf = {
    rust-review = "rust";
    nix-review = "nix";
  };

  # The settings go through shellHook, not mkShell's `env`: consumers compose this shell with `inputsFrom`,
  # which merges `shellHook` but drops `env`. The token is NOT here — only the wrapper loads it.
  #
  # `$HOME/.claude` is Claude's OWN default, so the module does not export CLAUDE_CONFIG_DIR — it only
  # resolves one to seed. An external `export CLAUDE_CONFIG_DIR=…` (what devbox does per project, and the
  # supported way to get per-project config) therefore wins by simply being what Claude reads.
  claudeShellHook = ''
    ${import ./_claude-settings.nix}
    # WRITES ONLY WHERE IT HAS BEEN TOLD TO. Entering a devShell must not create or seed state in the
    # user's real home — before this, an unset CLAUDE_CONFIG_DIR defaulted to `$HOME/.claude` and the
    # hook did `mkdir -p` + wrote `.claude.json` there, so merely entering the shell side-effected the
    # workstation's home. Seeding is for a config dir the CONSUMER pointed somewhere deliberate (devbox
    # sets it per project); with it unset, Claude uses its own `~/.claude` and runs its own onboarding,
    # which is the user's business and not a shell hook's.
    if [ -n "''${CLAUDE_CONFIG_DIR:-}" ]; then
      mkdir -p "$CLAUDE_CONFIG_DIR"

      # Skip Claude's first-run onboarding/login wizard on a fresh config dir. `hasCompletedOnboarding`
      # is MUTABLE state Claude keeps in .claude.json (not policy — no env var or settings key flips
      # it), so seed it CREATE-IF-ABSENT: never clobber a real config, and the OAuth token still does
      # the actual auth (auth != onboarding).
      if [ ! -e "$CLAUDE_CONFIG_DIR/.claude.json" ]; then
        printf '%s\n' '{"hasCompletedOnboarding":true}' > "$CLAUDE_CONFIG_DIR/.claude.json"
      fi
    fi

    echo "🤖 Claude Code Development Environment loaded"
    echo "======================================"
    echo "Claude version: $(claude -v 2>/dev/null || echo unknown)"
    # No apostrophe in the fallback: inside `''${VAR:-word}` a lone `'` opens a quote bash never closes,
    # and the whole hook dies with "unexpected EOF while looking for matching `'`".
    echo "CLAUDE_CONFIG_DIR: ''${CLAUDE_CONFIG_DIR:-(unset, Claude uses its own default)}"
    echo ""
  '';
in
{
  options.perSystem = flake-parts-lib.mkPerSystemOption (
    {
      config,
      pkgs,
      system,
      ...
    }:
    let
      cfg = config.ai.claude;

      wrap =
        skipPermissions:
        mkClaude {
          inherit pkgs skipPermissions;
          inherit (cfg) package tokenFile;
        };

      wanted = name: !(languageOf ? ${name}) || config.languages.${languageOf.${name}}.enable or false;

      choice = shared.options {
        skill = name: cfg.enable && wanted name;
        agent = _: cfg.enable;
      };
    in
    {
      # Not under `ai.claude`: the choice, and the format of a skill, are not Claude's. A choice does nothing until
      # something installs it: ../session or a home, see ./_home.nix.
      options.ai = { inherit (choice) skills agents; };

      options.ai.claude = {
        enable = mkEnableOption "Claude Code integration";

        dangerouslySkipPermissions = mkOption {
          type = types.bool;
          default = false;
          description = "Skip permission checks in Claude Code wrapper";
        };

        # No vendored manifest. This used to default to
        # `pkgs.claude-code.override { manifest = ./claude-manifest.json; }` to run ahead of a lagging
        # channel, which worked until nixpkgs kept the argument named `manifest` while changing what it
        # must contain (`manifest.json` + `installBin` -> `manifest.zst.json` + `unzstd`). Consumers set
        # `inputs.nixpkgs.follows`, so a manifest vendored here always meets a nixpkgs of a different
        # era, and the mismatch cannot fail at eval — only in installPhase, on their lock bump.
        #
        # Instead: the WHOLE package from one pinned nixpkgs commit, evaluated against that nixpkgs — so the
        # manifest and the nixpkgs reading it are always locked together, which is exactly what the vendored
        # manifest could not guarantee. The commit may be ahead of the channel, which can lack the claude a new
        # model needs. It moves only by hand (docs/claude-release.md); a consumer can still set its own package.
        package = mkOption {
          type = types.package;
          default =
            (import nixpkgs-claude {
              inherit system;
              config.allowUnfree = true;
              # Left out, an impure evaluation reads the user's own overlays.
              overlays = [ ];
            }).claude-code;
          defaultText = lib.literalExpression "claude-code from nix-devx's nixpkgs-claude";
          description = "The claude-code package the wrapper and both devShells run.";
        };

        tokenFile = mkOption {
          type = types.nullOr types.str;
          default = null;
          example = "$HOME/.config/sops-nix/secrets/claude_oauth_token";
          description = "File the wrapper reads CLAUDE_CODE_OAUTH_TOKEN from at run time, unless it is already set.";
        };

        devShell = mkOption {
          type = types.package;
          readOnly = true;
          description = "Claude Code development shell (respects dangerouslySkipPermissions)";
        };

        devShellUnrestricted = mkOption {
          type = types.package;
          readOnly = true;
          description = "Claude Code development shell (always skips permissions)";
        };
      };

      config = mkIf cfg.enable {
        # Main wrapper respects the dangerouslySkipPermissions config
        packages.claude-wrapper = wrap cfg.dangerouslySkipPermissions;

        # Main devShell - respects dangerouslySkipPermissions config
        ai.claude.devShell = pkgs.mkShellNoCC {
          nativeBuildInputs = with pkgs; [
            nodejs
            config.packages.claude-wrapper
          ];

          shellHook = claudeShellHook;
        };

        # Unrestricted devShell - always skips permissions
        # Use this for trusted environments like devcontainers
        ai.claude.devShellUnrestricted = pkgs.mkShellNoCC {
          nativeBuildInputs = with pkgs; [
            nodejs
            (wrap true)
          ];

          shellHook = claudeShellHook;
        };
      };
    }
  );
}
