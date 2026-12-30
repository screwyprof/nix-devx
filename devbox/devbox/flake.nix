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
    # The operator's home, which this flake extends. It follows our inputs so one nixpkgs serves both.
    operator = {
      url = "github:screwyprof/nix-config/3c73c53efe3ac2c003c5015d21ccc8cec4d81de6";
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
          inputs.nix-devx.flakeModules.languages-rust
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

            languages.nix.enable = true;
            languages.rust.enable = true;
            ai.claude.enable = true;

            devShells.default = pkgs.mkShell { };
          };

        # devbox is a native project, so it extends the operator's native home.
        flake.devbox.aarch64-linux.home = withSystem "aarch64-linux" (
          { config, ... }:
          ((inputs.operator.lib.nativeProjectHomeConfig { project = "devbox"; }).extendModules {
            modules = [
              {
                home.file.".claude/agents/reviewer.md".source = "${inputs.nix-devx}/agents/reviewer.md";
                home.file.".claude/skills/audit".source = "${inputs.nix-devx}/skills/audit";
                home.file.".claude/skills/nix-review".source = "${inputs.nix-devx}/skills/nix-review";
                home.file.".claude/skills/rust-review".source = "${inputs.nix-devx}/skills/rust-review";

                editors.vscode.enable = true;
                editors.vscode.extensions = config.editors.vscode.extensions;
                editors.vscode.settings = config.editors.vscode.settings // {
                  "editor.formatOnSave" = true; # the pre-commit hook rejects unformatted code
                  "files.watcherExclude"."**/target/**" = true; # several GB
                  # Not set: `rust-analyzer.cargo.targetDir`. It stops rust-analyzer and cargo blocking each other, at the
                  # cost of a second target directory under a quota already hit.
                };
              }
            ];
          }).activationPackage
        );
      }
    );
}
