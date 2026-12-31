{
  # Session flake for wp-legacy. How to use and install it: devbox/README.md in nix-devx.
  #
  # Only the session's tools. The legacy stack is too old for nixpkgs and runs in containers. `up` refuses a flake
  # whose shell does not build, so build it after every lock update.
  description = "devbox cage session — wp-legacy";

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

            ai.claude.enable = true;

            devShells.default = pkgs.mkShell {
              inputsFrom = [
                config.ai.claude.devShell
              ];
              packages = [
                pkgs.python3
                # uv resolves and installs far faster than pip and manages the venv itself; pip still
                # works inside the venv below, so this is an addition rather than a replacement.
                pkgs.uv
                # A source distribution with a C extension compiles at install time, so pip needs a
                # toolchain and the usual headers present. Without these, `pip install` fails on any
                # package that has no wheel for this platform.
                pkgs.gcc
                pkgs.pkg-config
                pkgs.zlib
                pkgs.openssl
              ];

              shellHook = ''
                # WHY A VENV IS THE ANSWER, not a workaround: nixpkgs' python lives read-only in the
                # store, so `pip install` has nowhere to write, and nixpkgs additionally patches out
                # `--user`. A venv gives pip a writable `site-packages` while still using the store
                # interpreter. This is the supported path.
                #
                # ANCHORED, NOT $PWD-RELATIVE. `up` MATERIALISES this env once (`nix print-dev-env`) with
                # cwd set to a transient render directory under /run — which is a TMPFS. Measured: a
                # $PWD-relative venv landed in /run/devbox/session-render/.venv, so it worked and then
                # vanished on the next cage restart, and was nowhere near the project.
                VENV_ROOT=''${VENV_ROOT:-/workspace}
                if [ -d "$VENV_ROOT" ] && [ -w "$VENV_ROOT" ]; then
                  # The venv outlives the store path of its Python. Only a dead one is made again, which keeps the
                  # installed packages, but a new minor version does not see them.
                  if ! "$VENV_ROOT/.venv/bin/python3" -c "" 2>/dev/null; then
                    again=
                    if [ -d "$VENV_ROOT/.venv/lib" ] && [ ! -d "$VENV_ROOT/.venv/lib/python${pkgs.python3.pythonVersion}" ]; then
                      again=" for Python ${pkgs.python3.pythonVersion}; install your packages again"
                    fi
                    echo "creating $VENV_ROOT/.venv$again"
                    # venv keeps a link that is already there, also a dead one.
                    if [ -d "$VENV_ROOT/.venv/bin" ]; then
                      find "$VENV_ROOT/.venv/bin" -name 'python*' -xtype l -delete
                    fi
                    python3 -m venv "$VENV_ROOT/.venv"
                  fi
                  # shellcheck disable=SC1091
                  . "$VENV_ROOT/.venv/bin/activate"
                  export PIP_CACHE_DIR="$VENV_ROOT/.cache/pip"
                fi

                # BINARY (manylinux) WHEELS NEED LD_LIBRARY_PATH, NOT nix-ld — this distinction is the
                # whole difference between working and not, and it is easy to get wrong:
                #
                #   nix-ld rewrites the INTERPRETER for a foreign EXECUTABLE. A wheel's `.so` is not
                #   executed, it is dlopen'd by a nix python that already has a valid interpreter — so
                #   the resolver never consults NIX_LD_LIBRARY_PATH. Measured: with NIX_LD set and
                #   LD_LIBRARY_PATH unset, `import numpy` dies with
                #   "libstdc++.so.6: cannot open shared object file".
                #
                # So LD_LIBRARY_PATH is what carries the dlopen case. NIX_LD stays because some wheels
                # also ship prebuilt executables (node, protoc, solc), and those DO need it.
                export LD_LIBRARY_PATH="${
                  pkgs.lib.makeLibraryPath [
                    pkgs.stdenv.cc.cc # libstdc++/libgcc — the one nearly every C-extension wheel wants
                    pkgs.zlib
                    pkgs.openssl
                    pkgs.libffi
                    pkgs.libxml2
                    pkgs.libxslt
                    pkgs.libxcrypt-legacy
                  ]
                }''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
                export NIX_LD="$(cat ${pkgs.stdenv.cc}/nix-support/dynamic-linker)"
                export NIX_LD_LIBRARY_PATH="$LD_LIBRARY_PATH"
              '';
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
