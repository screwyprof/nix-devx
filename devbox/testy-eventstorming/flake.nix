{
  # Session flake for testy-eventstorming. How to use and install it: devbox/README.md in nix-devx.
  #
  # This devShell is only the ambient base a session logs into. The repo's own `nix develop` layers on top and comes
  # first on PATH. `up` refuses a flake whose shell does not build, so build it after every lock update.
  description = "devbox cage session — testy-eventstorming";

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

            # Each language brings its tools and its VS Code extensions and settings.
            languages.go.enable = true;
            languages.nix.enable = true;
            languages.rust.enable = true;
            ai.claude.enable = true;

            devShells.default = pkgs.mkShell {
              inputsFrom = [
                config.languages.go.devShell
                config.languages.nix.devShell
                config.languages.rust.devShell
                config.ai.claude.devShell
              ];
              # Context Mapper's map generator needs Graphviz on PATH. The rest is for the terminal: the
              # extensions bring their own Java.
              packages = [
                pkgs.jdk
                pkgs.plantuml
                pkgs.graphviz
              ];
            };
          };

        # `devbox-cage` is the cage home; a native project needs a different base.
        flake.devbox.aarch64-linux.home = withSystem "aarch64-linux" (
          { config, pkgs, ... }:
          (inputs.operator.homeConfigurations.devbox-cage.extendModules {
            modules = [
              {
                home.file.".claude/agents/reviewer.md".source = "${inputs.nix-devx}/agents/reviewer.md";
                home.file.".claude/skills/audit".source = "${inputs.nix-devx}/skills/audit";
                home.file.".claude/skills/rust-review".source = "${inputs.nix-devx}/skills/rust-review";

                editors.vscode.enable = true;
                editors.vscode.extensions =
                  config.editors.vscode.extensions
                  ++ (
                    let
                      catalog = inputs.nix-devx.lib.vscodeCatalog pkgs;
                    in
                    [
                      catalog."contextmapper.context-mapper-vscode-extension"
                      catalog."jebbs.plantuml"
                    ]
                  );
                editors.vscode.settings = config.editors.vscode.settings;
              }
            ];
          }).activationPackage
        );
      }
    );
}
