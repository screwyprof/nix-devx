{
  # Session flake for unison, a playground for several languages. How to use and install it: devbox/README.md in
  # nix-devx.
  #
  # The repo has no flake of its own, so this shell brings its tools. `up` refuses a flake whose shell does not build,
  # so build it after every lock update.
  description = "devbox cage session — unison";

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
          inputs.nix-devx.flakeModules.languages-go
          inputs.nix-devx.flakeModules.languages-haskell
          inputs.nix-devx.flakeModules.languages-nix
          inputs.nix-devx.flakeModules.languages-ocaml
          inputs.nix-devx.flakeModules.languages-scala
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
            languages.go.enable = true;
            languages.haskell.enable = true;
            languages.nix.enable = true;
            languages.ocaml.enable = true;
            languages.scala.enable = true;
            ai.claude.enable = true;
            editors.vscode.go = "jetbrains";

            devShells.default = pkgs.mkShell {
              inputsFrom = [
                config.languages.go.devShell
                config.languages.haskell.devShell
                config.languages.nix.devShell
                config.languages.ocaml.devShell
                config.languages.scala.devShell
                config.ai.claude.devShell
              ];
              # UCM keeps its codebase in ~/.unison, which survives `down`.
              packages = [ pkgs.unison-ucm ];
            };
          };

        # `devbox-cage` is the cage home; a native project needs a different base.
        flake.devbox.aarch64-linux.home = withSystem "aarch64-linux" (
          { config, ... }:
          (inputs.operator.homeConfigurations.devbox-cage.extendModules {
            modules = [
              {
                imports = [ inputs.nix-devx.homeModules.ai ];
                ai = { inherit (config.ai) skills agents; };

                editors.vscode.enable = true;
                editors.vscode.extensions = config.editors.vscode.extensions;
                editors.vscode.settings = config.editors.vscode.settings;
              }
            ];
          }).activationPackage
        );
      }
    );
}
