{
  # Session flake for devbox-agentic, which runs OpenHands Agent Canvas. How to use and install it: devbox/README.md in
  # nix-devx.
  #
  # WHAT RUNS, and why in this shape (docs/SELF_HOSTING.md, OpenHands f7fb0c4):
  #   agent-canvas  `npx @openhands/agent-canvas --public` — brings up the static frontend, the agent
  #                 server (:18000), the automation backend (:18001) and an ingress proxy on :8000
  #                 that routes by path. The proxy listens on EVERY interface of the cage and 1.16.0
  #                 has no option for it, so LOCAL_BACKEND_API_KEY is what guards it. `--public` keeps
  #                 that key OUT of the frontend bundle: the UI prompts for it instead.
  #   caddy         TLS terminator on 127.0.0.1:8443 in front of the HTTP-only ingress. Upstream's guide uses
  #                 nginx + Let's Encrypt for a public host; a cage is reached over an SSH tunnel, so
  #                 Caddy's internal CA for `localhost` is the right analogue — and Safari refuses
  #                 Secure cookies over plain http://localhost, which is what forces TLS at all.
  #
  # SECRETS NEVER TOUCH NIX. The store is world-readable, so nothing here embeds a token. The units
  # source /run/devbox/secrets.env at start, which devbox delivers from the refs in
  # .devbox/secrets.toml (GH_TOKEN, CLAUDE_CODE_OAUTH_TOKEN, LOCAL_BACKEND_API_KEY). OpenHands keeps
  # its own copy in ~/.openhands/secrets.json — its file, in the durable home, never rendered by us.
  description = "devbox cage session — devbox-agentic";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    # The operator's home, which this flake extends. It follows our inputs so one nixpkgs serves both.
    operator = {
      url = "github:screwyprof/nix-config/f2a2124bb3f894a2b6266010f24973f9f5397033";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
      inputs.import-tree.follows = "nix-devx/import-tree";
    };
    # By remote, not by path: the installed copy has no checkout around it.
    nix-devx = {
      url = "github:screwyprof/nix-devx";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } (
      { withSystem, ... }:
      {
        systems = [ "aarch64-linux" ];

        imports = [
          inputs.nix-devx.flakeModules.languages-nix
          inputs.nix-devx.flakeModules.ai-claude
          inputs.nix-devx.flakeModules.editors-vscode
        ];

        perSystem =
          {
            config,
            pkgs,
            system,
            ...
          }:
          {
            # Some of the VS Code extensions are unfree.
            _module.args.pkgs = import inputs.nixpkgs {
              inherit system;
              config.allowUnfree = true;
            };

            # Each language brings its tools and its VS Code extensions and settings.
            languages.nix.enable = true;
            ai.claude.enable = true;

            devShells.default = pkgs.mkShell {
              inputsFrom = [
                config.languages.nix.devShell
                # Agents drive claude without a terminal, so a permission prompt would hang. The cage is the boundary.
                config.ai.claude.devShellUnrestricted
              ];
              packages = with pkgs; [
                nodejs_22
                uv
                caddy
                git
                curl
                openssl
                jq
              ];
            };
          };

        flake.devbox.aarch64-linux.home = withSystem "aarch64-linux" (
          { config, pkgs, ... }:
          let
            # Reached over an SSH tunnel, so `localhost` is the right name and Caddy's internal CA is
            # the right issuer — no public DNS, no ACME. Trust its root certificate once:
            #   ~/.local/share/caddy/pki/authorities/local/root.crt
            caddyfile = pkgs.writeText "Caddyfile" ''
              {
                # No privileged :80 redirect vhost — this runs unprivileged inside the cage.
                auto_https disable_redirects
              }

              localhost:8443 {
                # The site address names the certificate; without `bind` Caddy listens on every interface.
                bind 127.0.0.1
                tls internal
                reverse_proxy 127.0.0.1:8000
              }
            '';

            # A boot-time user unit gets NO devShell PATH and NO secrets in its environment — that is
            # the documented consequence of the linger floor (the devbox repo's docs/decisions.md, 2026-08-04). So the
            # unit builds both explicitly: an absolute PATH, and secrets sourced from the file devbox
            # writes. `set -a` exports every name it defines without this script naming any of them.
            claudeUnrestricted = inputs.nix-devx.lib.mkClaude {
              inherit pkgs;
              skipPermissions = true;
            };

            startAgentCanvas = pkgs.writeShellScript "agent-canvas-start" ''
              set -euo pipefail
              # `bash` is not optional: npm spawns `sh` to run a package's install scripts, and without
              # it the install dies `enoent spawn sh` several minutes in, after the download. gnutar/gzip
              # are the same class — npm shells out to them for tarballs.
              export PATH=${
                pkgs.lib.makeBinPath [
                  # The devShell has claude; without this the UNIT does not, and the unit is what the agent
                  # server inherits.
                  #
                  # THE WRAPPER, not `pkgs.claude-code`: ACP is non-interactive, so a permission prompt
                  # has no tty and the turn hangs. `claudeUnrestricted` always passes
                  # `--dangerously-skip-permissions`. Recovered from the pre-existing agent-canvas
                  # bootstrap, whose flake made the same call for the same stated reason.
                  claudeUnrestricted
                  pkgs.bash
                  pkgs.nodejs_22
                  pkgs.uv
                  pkgs.git
                  pkgs.curl
                  pkgs.coreutils
                  pkgs.openssl
                  pkgs.gnutar
                  pkgs.gzip
                  pkgs.which
                  pkgs.jq
                ]
              }
              # The ACP agent (`agent_kind = "acp"`, server `claude-code`) runs `@agentclientprotocol/claude-agent-acp`,
              # which ignores PATH: without this it starts the claude that npm downloads with it. Not the unrestricted
              # one: the adapter passes the permission mode itself.
              export CLAUDE_CODE_EXECUTABLE=${inputs.nix-devx.lib.mkClaude { inherit pkgs; }}/bin/claude
              if [ -r /run/devbox/secrets.env ]; then
                set -a; . /run/devbox/secrets.env; set +a
              fi
              : "''${LOCAL_BACKEND_API_KEY:?not delivered — check .devbox/secrets.toml and re-up}"

              # `CLAUDE_CODE_OAUTH_TOKEN` is not sufficient on its own: the claude CLI also wants
              # `hasCompletedOnboarding` in ~/.claude.json, or it tries interactive onboarding and dies
              # with nothing useful on a non-tty. A fresh cage home has no such file — claude writes one
              # on first run WITHOUT the flag (measured: 481 bytes, key absent), so this cannot be left
              # to first-run behaviour.
              #
              # MERGED, never overwritten. That file is live config the CLI rewrites (tmp+rename), so a
              # store symlink or a blind `echo >` would either break its writes or discard them.
              claude_json="$HOME/.claude.json"
              if [ -f "$claude_json" ]; then
                tmp=$(mktemp "$HOME/.claude.json.XXXXXX")
                if jq '."hasCompletedOnboarding" = true' "$claude_json" >"$tmp" 2>/dev/null; then
                  mv -f "$tmp" "$claude_json"
                else
                  rm -f "$tmp"
                fi
              else
                printf '{"hasCompletedOnboarding":true}\n' >"$claude_json"
              fi

              # Pinned: this process holds the tokens, so a new release must not start by itself. 1.17.0 and
              # later need Node 24, so raise the version and `nodejs_22` together.
              exec npx --yes @openhands/agent-canvas@1.16.0 --public
            '';
          in
          (inputs.operator.homeConfigurations.devbox-cage.extendModules {
            modules = [
              {
                editors.vscode.enable = true;
                editors.vscode.extensions = config.editors.vscode.extensions;
                editors.vscode.settings = config.editors.vscode.settings;

                systemd.user.services.agent-canvas = {
                  Unit = {
                    Description = "OpenHands Agent Canvas (ingress :8000)";
                    After = [ "network.target" ];
                  };
                  Service = {
                    ExecStart = "${startAgentCanvas}";
                    Restart = "on-failure";
                    RestartSec = 5;
                    # npx writes its cache under $HOME; the durable home is where it belongs.
                    WorkingDirectory = "%h";
                  };
                  Install.WantedBy = [ "default.target" ];
                };

                systemd.user.services.caddy = {
                  Unit = {
                    Description = "Caddy TLS terminator 127.0.0.1:8443 -> 127.0.0.1:8000";
                    After = [ "agent-canvas.service" ];
                    Wants = [ "agent-canvas.service" ];
                  };
                  Service = {
                    ExecStart = "${pkgs.caddy}/bin/caddy run --config ${caddyfile} --adapter caddyfile";
                    Restart = "on-failure";
                    RestartSec = 5;
                    WorkingDirectory = "%h";
                  };
                  Install.WantedBy = [ "default.target" ];
                };
              }
            ];
          }).activationPackage
        );
      }
    );
}
