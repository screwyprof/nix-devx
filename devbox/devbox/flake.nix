{
  # Session flake for devbox itself. How to use and install it: devbox/README.md in nix-devx.
  #
  # The repo's own `nix develop` brings the toolchain, so this shell is empty: a second one here would come before it in
  # an editor terminal. The languages below only choose the VS Code extensions and settings.
  description = "devbox native session — devbox";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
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
    flake-parts.lib.mkFlake { inherit inputs; } {
      systems = [ "aarch64-linux" ];

      imports = [
        inputs.nix-devx.flakeModules.languages-nix
        inputs.nix-devx.flakeModules.languages-rust
        inputs.nix-devx.flakeModules.ai-claude
        inputs.nix-devx.flakeModules.editors-vscode
        inputs.nix-devx.flakeModules.session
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

          languages.nix.enable = true;
          languages.rust.enable = true;
          ai.claude.enable = true;
          editors.vscode.settings = {
            "editor.formatOnSave" = true; # the pre-commit hook rejects unformatted code
            "files.watcherExclude"."**/target/**" = true; # several GB
            # Not set: `rust-analyzer.cargo.targetDir`. It stops rust-analyzer and cargo blocking each other, at the
            # cost of a second target directory under a quota already hit.
          };

          devShells.default = pkgs.mkShell { inputsFrom = [ config.session.devShell ]; };
        };
    };
}
