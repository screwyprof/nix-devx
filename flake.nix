{
  description = "nix-devx - Modular development environments with flake-parts";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    # claude-code only (modules/ai/_claude.nix): master runs ahead of the channel. Deliberately NOT followed.
    nixpkgs-master.url = "github:NixOS/nixpkgs/master";
    # VS Code extensions only (modules/editors/_vscode-catalog.nix). Pinned to a commit, so `nix flake update` leaves it
    # alone: moving it changes extensions, which are vetted first. Deliberately NOT followed.
    nixpkgs-vscode.url = "github:NixOS/nixpkgs/dc6ea0273c338051f4e9a3cbfc6f6525e1a04aa0";
    flake-parts.url = "github:hercules-ci/flake-parts";
    import-tree.url = "github:vic/import-tree";
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } (
      { lib, ... }:
      {
        imports = [
          inputs.flake-parts.flakeModules.partitions
          (inputs.import-tree ./modules)
        ];

        systems = lib.systems.flakeExposed;

        # Map dev-specific attributes to the dev partition
        partitionedAttrs = {
          devShells = "dev";
          checks = "dev";
          formatter = "dev";
        };

        # Dev partition with extra inputs
        partitions.dev.extraInputsFlake = ./dev;
        partitions.dev.module = ./dev/flake-module.nix;
      }
    );
}
