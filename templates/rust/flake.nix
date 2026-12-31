{
  description = "Rust project with nix-devx";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    git-hooks = {
      url = "github:cachix/git-hooks.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-devx = {
      url = "github:screwyprof/nix-devx";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
    };
  };

  outputs =
    inputs@{ flake-parts, nix-devx, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } (
      { lib, ... }:
      {
        imports = [
          inputs.git-hooks.flakeModule
          nix-devx.flakeModules.languages-rust
        ];

        systems = lib.systems.flakeExposed;

        perSystem =
          { config, pkgs, ... }:
          {
            languages.rust.enable = true;
            languages.rust.hooks = true;

            # `nix flake check` has no network, and clippy needs the project's dependencies. The hooks run on
            # commit; run them all with `prek run --all-files`.
            pre-commit.check.enable = false;

            devShells.default = pkgs.mkShellNoCC {
              inputsFrom = [
                config.languages.rust.devShell
                config.pre-commit.devShell
              ];

              shellHook = ''
                echo "Rust Project"
                echo "============"
                echo ""
                echo "Available commands:"
                echo "  cargo run          - Run the project"
                echo "  cargo test         - Run tests"
                echo "  cargo clippy       - Run linter"
                echo "  cargo fmt          - Format code"
                echo ""
              '';
            };
          };
      }
    );
}
