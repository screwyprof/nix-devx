{
  description = "nix-devx - Modular development environments with flake-parts";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    # claude-code only (modules/ai/_mk-claude.nix). Pinned to a commit, so `nix flake update` leaves it alone: moving it
    # changes the claude everyone runs. See docs/claude-release.md. Deliberately NOT followed.
    # 2.1.355, taken when a day old: Opus 5.6 needs at least 2.1.354.
    nixpkgs-claude.url = "github:NixOS/nixpkgs/e69cd10943bbcb06fcbbbf5ac3b5510a23bc58c4";
    # VS Code and its extensions only (modules/editors/_vscode-release.nix and _vscode-catalog.nix). Pinned to a commit, so
    # `nix flake update` leaves it alone: moving it changes both, which are vetted first. Deliberately NOT followed.
    nixpkgs-vscode.url = "github:NixOS/nixpkgs/dc6ea0273c338051f4e9a3cbfc6f6525e1a04aa0";
    flake-parts.url = "github:hercules-ci/flake-parts";
    import-tree.url = "github:vic/import-tree";
  };

  outputs =
    inputs@{ flake-parts, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [
        inputs.flake-parts.flakeModules.partitions
        (inputs.import-tree ./modules)
      ];

      # For this repository's own shells, checks and packages. The modules take the systems of whoever imports them.
      systems = [
        "aarch64-darwin"
        "aarch64-linux"
        "x86_64-linux"
      ];

      # Map dev-specific attributes to the dev partition
      partitionedAttrs = {
        devShells = "dev";
        checks = "dev";
        formatter = "dev";
      };

      # Dev partition with extra inputs
      partitions.dev.extraInputsFlake = ./dev;
      partitions.dev.module = ./dev/flake-module.nix;
    };
}
