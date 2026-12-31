{
  description = "Go project with nix-devx";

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
          nix-devx.flakeModules.languages-go
        ];

        systems = lib.systems.flakeExposed;

        perSystem =
          { config, pkgs, ... }:
          {
            languages.go.enable = true;
            languages.go.hooks = true;

            # `nix flake check` has no network, and golangci-lint needs the project's dependencies. The hooks run on
            # commit; run them all with `prek run --all-files`.
            pre-commit.check.enable = false;

            devShells.default = pkgs.mkShellNoCC {
              inputsFrom = [
                config.languages.go.devShell
                config.pre-commit.devShell
              ];

              shellHook = ''
                echo "Go Project"
                echo "=========="
                echo ""
                echo "Available commands:"
                echo "  go run .           - Run the project"
                echo "  go test ./...      - Run tests"
                echo "  gofumpt -l .       - Check formatting"
                echo "  golangci-lint run  - Run linter"
                echo ""
              '';
            };
          };
      }
    );
}
