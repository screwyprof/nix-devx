{ lib, flake-parts-lib, ... }:
let
  inherit (lib)
    mkEnableOption
    mkIf
    mkMerge
    mkOption
    optionalAttrs
    optionals
    types
    ;
in
{
  options.perSystem = flake-parts-lib.mkPerSystemOption (
    {
      config,
      pkgs,
      options,
      ...
    }:
    let
      cfg = config.languages.rust;
      hasTreefmt = options ? treefmt;
      hasPreCommit = options ? pre-commit;

      # What the hooks need on PATH, where cargo looks for its subcommands. Every tool: a commit made outside the dev
      # shell has none of them.
      hookPath = lib.makeBinPath (
        if cfg.toolchain != null then
          [ cfg.toolchain ]
        else
          [
            pkgs.cargo
            pkgs.rustc
            pkgs.rustfmt
            pkgs.clippy
          ]
      );

      # The LLVM that rustc itself uses: coverage data is only readable by the matching version.
      llvmBin = "${lib.getBin pkgs.rustc.llvmPackages.llvm}/bin";

      # cargo-llvm-cov's `issue520` test expects the build-dir layout cargo had before 1.100, so nixpkgs cannot build
      # it there. Only then is it overridden: anywhere else the cached build is used. Drop this once nixpkgs carries
      # https://github.com/NixOS/nixpkgs/pull/607606.
      cargoLlvmCov =
        if
          pkgs.cargo-llvm-cov.version == "0.9.4"
          && lib.versionAtLeast pkgs.rustc.version "1.100"
          && !(lib.elem "--skip=issue520" (pkgs.cargo-llvm-cov.checkFlags or [ ]))
        then
          pkgs.cargo-llvm-cov.overrideAttrs (old: {
            checkFlags = (old.checkFlags or [ ]) ++ [ "--skip=issue520" ];
          })
        else
          pkgs.cargo-llvm-cov;

    in
    {
      options.languages.rust = {
        enable = mkEnableOption "Rust language tooling";

        srcDir = mkOption {
          type = types.str;
          default = ".";
          description = ''
            Path to the Rust source directory relative to the git repository root.
            Used by hooks to locate Cargo.toml when the crate lives in a subdirectory.
          '';
        };

        toolchain = mkOption {
          type = types.nullOr types.package;
          default = null;
          description = ''
            Rust toolchain package. null → nixpkgs stable (rustc, cargo, rustfmt, clippy, rust-analyzer).

            Typical fenix usage — stable with specific components and a cross target:
              inputs.fenix.packages.''${system}.combine [
                (inputs.fenix.packages.''${system}.stable.withComponents
                  [ "rustc" "cargo" "rustfmt" "clippy" "rust-src" "rust-analyzer" "llvm-tools" ])
                inputs.fenix.packages.''${system}.targets."wasm32-unknown-unknown".stable.rust-std
              ]

            To switch channel, replace "stable" with "nightly" in both places.
            Pinned by fenix's flake.lock — no per-release sha256 required.
          '';
        };

        hooks = mkEnableOption ''
          Pre-commit hooks (cargo fmt + clippy) via git-hooks.nix.
          Requires importing inputs.git-hooks.flakeModule in the consuming flake.
        '';

        formatters = mkEnableOption ''
          nix fmt integration via treefmt (rustfmt).
          Requires importing inputs.treefmt-nix.flakeModule in the consuming flake.
        '';

        cargoHome = mkOption {
          type = types.str;
          default = "\${XDG_DATA_HOME:-$HOME/.local/share}/cargo";
          description = "Cargo home directory (registry cache, credentials, installed binaries)";
        };

        coverage = mkOption {
          type = types.bool;
          default = true;
          description = ''
            Include cargo-llvm-cov and lcov for code coverage.

            cargo-llvm-cov requires matching LLVM versions between the profiler tools
            and the compiler. The default toolchain is set up for it; with a fenix toolchain, include the
            llvm-tools component. To use another LLVM, export LLVM_COV and LLVM_PROFDATA from your shellHook: a value
            set as a shell attribute is overwritten.
          '';
        };

        devShell = mkOption {
          type = types.package;
          readOnly = true;
          description = "Rust development shell, composable via inputsFrom";
        };
      };

      config = mkIf cfg.enable (mkMerge [
        {
          languages.rust.devShell = pkgs.mkShellNoCC {
            nativeBuildInputs =
              (
                if cfg.toolchain != null then
                  [ cfg.toolchain ]
                else
                  with pkgs;
                  [
                    rustc
                    cargo
                    rustfmt
                    clippy
                    rust-analyzer
                  ]
              )
              ++ [
                pkgs.bacon
                pkgs.cargo-edit
                pkgs.cargo-audit
                pkgs.cargo-nextest
                pkgs.cargo-watch
              ]
              ++ optionals cfg.coverage [
                cargoLlvmCov
                pkgs.lcov
              ];

            shellHook = ''
              # All env vars exported here — top-level Nix attrs are NOT propagated
              # through inputsFrom, so this is the only reliable place to set them.
              export CARGO_HOME=''${CARGO_HOME:-${cfg.cargoHome}}
              # rustc links with `cc`. Only when there is none: as a package it would replace the project's own
              # compiler, and on macOS Xcode's, whose SDK has the libiconv that the `libc` crate links with.
              command -v cc >/dev/null || export PATH="$PATH:${pkgs.stdenv.cc}/bin"
              mkdir -p "$CARGO_HOME"
              ${lib.optionalString cfg.coverage (
                # An outer shell's values belong to its own rustc, so they are never kept.
                if cfg.toolchain == null then
                  ''
                    # nixpkgs' rustc has no llvm-tools component, which is where cargo-llvm-cov looks.
                    export LLVM_COV=${llvmBin}/llvm-cov LLVM_PROFDATA=${llvmBin}/llvm-profdata
                  ''
                else
                  "unset LLVM_COV LLVM_PROFDATA"
              )}
              export RUST_BACKTRACE=''${RUST_BACKTRACE:-full}
              export CARGO_NET_GIT_FETCH_WITH_CLI=''${CARGO_NET_GIT_FETCH_WITH_CLI:-true}
              export CARGO_HTTP_MULTIPLEXING=''${CARGO_HTTP_MULTIPLEXING:-true}
              ${
                if cfg.toolchain == null then
                  ''
                    export RUST_SRC_PATH=${pkgs.rustPlatform.rustLibSrc}
                  ''
                else
                  ''
                    export RUST_SRC_PATH=${cfg.toolchain}/lib/rustlib/src/rust/library
                  ''
              }

              echo "Rust development environment loaded"
              echo "Rust:  $(rustc --version)"
              echo "Cargo: $(cargo --version)"

            '';
          };
        }

        (optionalAttrs hasPreCommit {
          pre-commit.settings.hooks = mkIf cfg.hooks {
            cargo-fmt = {
              enable = true;
              name = "cargo fmt";
              entry = toString (
                pkgs.writeShellScript "cargo-fmt-hook" ''
                  export PATH="${hookPath}:$PATH"
                  ROOT=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
                  cd "$ROOT/${cfg.srcDir}"
                  exec cargo fmt --check
                ''
              );
              language = "system";
              types = [ "rust" ];
              pass_filenames = false;
            };
            clippy = {
              enable = true;
              name = "clippy";
              entry = toString (
                pkgs.writeShellScript "clippy-hook" ''
                  # Build scripts need a linker. Last, so that a project's own wins.
                  export PATH="${hookPath}:$PATH:${pkgs.stdenv.cc}/bin"
                  ROOT=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
                  cd "$ROOT/${cfg.srcDir}"
                  exec cargo clippy -- -D warnings
                ''
              );
              language = "system";
              types = [ "rust" ];
              pass_filenames = false;
            };
          };
        })
        (optionalAttrs hasTreefmt {
          treefmt.config = mkIf cfg.formatters {
            programs.rustfmt = {
              enable = true;
            }
            // optionalAttrs (cfg.toolchain != null) {
              # Use the fenix toolchain's rustfmt rather than nixpkgs rustfmt,
              # so the formatter edition matches the compiler.
              package = cfg.toolchain;
            };
          };
        })
      ]);
    }
  );
}
