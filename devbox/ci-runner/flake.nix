{
  description = "ci-runner session — a self-hosted GitHub Actions runner for screwyprof/devbox, declared";

  # WHY THIS IS A SESSION FLAKE AND NOT A DEVBOX CHANGE. A runner is TOOLING — the same call #225 made
  # for `claude`: the cage floor ships the mechanism, the project ships what it runs. Everything devbox
  # must provide already exists: `linger` so a project can own a long-running service (#422), the
  # `executor` egress allowlist (#446), secret staging, and the declared-home seam this flake uses.
  #
  # WHY DECLARED RATHER THAN PROVISIONED. The previous shape generated the unit with nix and INSTALLED it
  # with a script, so the unit was a regular file naming store paths that nothing rooted. A
  # `nix-collect-garbage` took `ci-runner-configure`, `ExecStartPre` failed `203/EXEC`, and the runner sat
  # offline with every workflow queued — silently, for a day. A cage cannot root its own closure
  # (`nix-store --add-root --indirect` registers the CLIENT path, which does not exist node-side).
  # Declaring the unit here puts it in the home generation, and devbox roots THAT from the node as
  # `cage-home-ci-runner` at every `up` — verified on `devbox-agentic`, whose service's `ExecStart` is
  # inside that gcroot's closure. The `root-unit` helper the old flake needed is therefore gone.
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-parts = {
      url = "github:hercules-ci/flake-parts";
      inputs.nixpkgs-lib.follows = "nixpkgs";
    };
    # The operator's own config, by LOCKED REF — this flake extends it and hands devbox a finished home.
    operator = {
      url = "github:screwyprof/nix-config/89c8d0fa9dbf4b222d326c7754b67bc4adc69ced";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.flake-parts.follows = "flake-parts";
      inputs.import-tree.follows = "nix-devx/import-tree";
    };
    # By REMOTE, not by path, even though this flake lives inside nix-devx: the lock then pins a published
    # rev and editing a module here does not silently change a running runner.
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

        perSystem =
          { pkgs, ... }:
          {
            devShells.default = pkgs.mkShell {
              packages = [
                pkgs.github-runner
                pkgs.cachix
              ];
            };
          };

        flake.devbox.aarch64-linux.home = withSystem "aarch64-linux" (
          { pkgs, ... }:
          # `.activationPackage`, NOT the configuration attrset: devbox builds
          # `<flake>#devbox.<system>.home` DIRECTLY, so this attribute must BE the derivation. Without it
          # the build fails `'devbox.aarch64-linux.home.type' is not a string but a set` — nix reading an
          # attrset where it wants a package — and `up` falls back to the operator profile with a warning
          # rather than failing, so the runner silently loses its unit.
          (inputs.operator.homeConfigurations.devbox-cage.extendModules {
            modules = [
              (inputs.nix-devx.lib.githubRunnerHomeModule {
                inherit pkgs;
                url = "https://github.com/screwyprof/devbox";
                name = "ci-runner";
                # Runs `pull_request` code, so it holds no secret — see `ci-trusted` for the runner that does.
                labels = [
                  "cage"
                  "nixos"
                  "aarch64-linux"
                ];
              })
            ];
          }).activationPackage
        );
      }
    );
}
