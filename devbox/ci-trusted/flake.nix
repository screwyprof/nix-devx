{
  description = "ci-trusted session — a self-hosted GitHub Actions runner for screwyprof/devbox that never runs PR code";

  # THE SECOND RUNNER EXISTS FOR ONE RULE: a job holding a secret must not share a runner with one that
  # executes `pull_request` code (devbox#445). `ci-runner` runs PR code and holds nothing; this one serves
  # jobs that hold a secret and never execute the checkout — the AI reviewer, which reads a PR as DATA.
  # Its labels are disjoint from `ci-runner`'s, so no workflow lands on both.
  #
  # LABELS ROUTE, THEY DO NOT AUTHORISE. Any workflow file in any branch may say `runs-on: trusted`, and a
  # personal repo has no runner groups to restrict which workflows may. The real boundary is who can push
  # a workflow file — the operator, and any token holding `Workflows: write`.
  #
  # Everything else — the unit, registration, the reasons — is `ci-runner`'s, shared through
  # `lib.githubRunnerHomeModule`; read that flake's README.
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
                name = "ci-trusted";
                labels = [ "trusted" ];
              })
            ];
          }).activationPackage
        );
      }
    );
}
