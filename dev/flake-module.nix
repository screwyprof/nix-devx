{
  inputs,
  flake-parts-lib,
  config,
  lib,
  self,
  ...
}:
{
  imports = [
    # nix-devx modules (imported by path)
    ../modules/languages/nix.nix
    ../modules/languages/rust.nix
    ../modules/languages/go.nix
    ../modules/languages/haskell.nix
    ../modules/languages/scala.nix
    ../modules/languages/ocaml.nix
    (flake-parts-lib.importApply ../modules/ai/_claude.nix { inherit (inputs) nixpkgs-claude; })

    # Dev-only external modules
    inputs.git-hooks.flakeModule
    inputs.mcp-servers-nix.flakeModule
  ];

  systems = lib.systems.flakeExposed;

  perSystem =
    {
      config,
      pkgs,
      system,
      ...
    }:
    {
      languages = {
        nix.enable = true;
        nix.hooks = true;
        rust.enable = true;
        go.enable = true;
        haskell.enable = true;
        scala.enable = true;
        ocaml.enable = true;
      };

      # Configure nix-filter for this project
      pre-commit.settings.src = inputs.nix-filter.lib.filter {
        root = ./..;
        include = [
          (inputs.nix-filter.lib.matchExt "nix")
          "flake.lock"
        ];
        exclude = [
          ".direnv"
          ".git"
          "result"
        ];
      };

      # nix-config imports nix-devx, so the reverse would be a cycle. A lock makes this transitive; templates
      # have none, so only their direct inputs are seen. An input named only as an `outputs` argument is seen in the
      # lock alone.
      pre-commit.settings.hooks.no-nix-config = {
        enable = true;
        name = "only devbox/ session flakes may depend on nix-config";
        # Not prek's `pygrep`: it needs a Python that the sandbox of `nix flake check` lacks.
        # Only grep's 1 (no match) passes; 2 is an unreadable file.
        entry = toString (
          pkgs.writeShellScript "no-nix-config" ''
            ${lib.getExe pkgs.gnugrep} -HinE '[/":<]nix-config([^[:alnum:]_-]|$)' -- "$@"
            [ $? -eq 1 ]
          ''
        );
        files = "(\\.nix|flake\\.lock)$";
        excludes = [ "^devbox/" ];
      };

      # Allow unfree packages (needed for claude-code)
      _module.args.pkgs = import inputs.nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };

      # Configure Claude Code
      ai.claude.enable = true;

      # Configure MCP servers.
      mcp-servers = {
        programs = {
          memory.enable = true;
          sequential-thinking.enable = true;
        };
        flavors.claude-code.enable = true;
      };

      devShells = {
        default = pkgs.mkShellNoCC {
          inputsFrom = [
            config.languages.nix.devShell
            config.ai.claude.devShell
            config.mcp-servers.devShell
            config.pre-commit.devShell
          ];

          nativeBuildInputs = [
            (pkgs.bats.withLibraries (p: [
              p.bats-support
              p.bats-assert
            ]))
            pkgs.delta
            pkgs.gnupg
            pkgs.shellcheck
            # vscode.bats compares extensions.json against the directory listing. Undeclared until now,
            # so those tests failed on a missing interpreter rather than on what they assert.
            pkgs.jq
          ];

          shellHook = ''
            echo "nix-devx"
            echo "========"
            echo "Modular development environments with flake-parts"
            echo ""
            echo "Available devShells:"
            echo "  nix develop .#default    - This shell (Nix + Claude tooling)"
            echo "  nix develop .#container  - Container shell (unrestricted Claude)"
            echo ""
          '';
        };

        container = pkgs.mkShellNoCC {
          inputsFrom = [
            config.languages.nix.devShell
            config.ai.claude.devShellUnrestricted
            config.mcp-servers.devShell
            config.pre-commit.devShell
          ];

          nativeBuildInputs = [
            (pkgs.bats.withLibraries (p: [
              p.bats-support
              p.bats-assert
            ]))
            pkgs.delta
            pkgs.gnupg
            pkgs.shellcheck
            # vscode.bats compares extensions.json against the directory listing. Undeclared until now,
            # so those tests failed on a missing interpreter rather than on what they assert.
            pkgs.jq
          ];

          shellHook = ''
            echo "nix-devx (container)"
            echo "===================="
            echo "Modular development environments with flake-parts"
            echo ""
            echo "Running in unrestricted mode (trusted container environment)"
            echo ""
          '';
        };

        # Direct shell — verifies tools and env vars
        "rust-test" = config.languages.rust.devShell;

        # Direct shell — verifies every Go tool is built with the configured Go
        "go-test" = config.languages.go.devShell;

        "haskell-test" = config.languages.haskell.devShell;
        "scala-test" = config.languages.scala.devShell;
        "ocaml-test" = config.languages.ocaml.devShell;

        # Nested shell — verifies env vars propagate through inputsFrom
        "rust-nested" = pkgs.mkShellNoCC {
          inputsFrom = [ config.languages.rust.devShell ];
          shellHook = ''
            echo "Nested Rust shell (inputsFrom propagation test)"
          '';
        };
      };
    };
}
