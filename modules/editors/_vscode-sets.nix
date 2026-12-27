# The language → VS Code extension table. A PURE function of pkgs, deliberately not a flake-parts
# module, because it has two consumers that cannot share one:
#
#   modules/editors/vscode.nix  — the adapter, INSIDE a shell eval, gated on `languages.<x>.enable`
#   modules/flake-modules.nix   — `flake.lib.vscodeExtensionsFor`, for consumers with no shell eval
#                                 at all (a home-manager config picking extensions for a laptop)
#
# One definition, two faces. Duplicating it would mean the pairing drifts, which is the whole reason
# these lists live beside the toolchains rather than in someone's personal config.
pkgs:
let
  e = pkgs.vscode-extensions;
  # Not in nixpkgs. A pin fixes exactly which bytes run and fails closed if the artifact changes.
  m = pkgs.vscode-utils.extensionFromVscodeMarketplace;

  # GoLand's engine: one VSIX per platform, bundling a JetBrains backend and its own Java runtime.
  goland =
    let
      inherit (pkgs.stdenv.hostPlatform) system;
      build =
        {
          aarch64-linux = {
            arch = "linux-arm64";
            hash = "sha256-P0HdY5uFY21PfDYe1KnhA+8dhrnJlEb8ENSbj+VTkvE=";
          };
          x86_64-linux = {
            arch = "linux-x64";
            hash = "sha256-c1SAr6VhL3rCjB8ckN4PZQx/lHg92MDPq1mhbx9LJRk=";
          };
          aarch64-darwin = {
            arch = "darwin-arm64";
            hash = "sha256-PtmwnFduJb1zE4tmvlUXbik0bJ/1zfLqaqB7lpBc+6s=";
          };
        }
        .${system} or (throw "nix-devx: JetBrains.goland-server is not pinned for ${system}");
    in
    (m (
      build
      // {
        publisher = "JetBrains";
        name = "goland-server";
        version = "0.0.240";
      }
    )).overrideAttrs
      (old: {
        # On every start it `chmod 0755`s its server launcher, which a read-only store refuses. So the call is
        # removed, and `restarter`, which ships without the bit, gets it here.
        postPatch = (old.postPatch or "") + ''
          chmod +x server/bin/restarter
          substituteInPlace out/dist/extension.js --replace-fail \
            '"win32"!==external_node_os_namespaceObject.platform()&&(0,external_fs_.chmodSync)(t,493),t}' \
            ' t}'
        '';
        meta = (old.meta or { }) // {
          license = pkgs.lib.licenses.unfree;
        };
      });

  # Work beside either Go engine.
  goTesting = [
    (m {
      publisher = "ryanluker";
      name = "vscode-coverage-gutters";
      version = "2.14.0";
      sha256 = "sha256-waF3FmncUsXqWFWGRy9X7RQ29BDRYlaqyFhEXg4HXNo=";
    })
    (m {
      publisher = "premparihar";
      name = "gotestexplorer";
      version = "0.1.13";
      sha256 = "sha256-CIqZ1yE9bAHuKvVcdD+Ph8kPgo/a9N+zqELYWxVV8F8=";
    })
  ];
in
{
  # Two engines for one language: pick ONE, both register themselves for Go files.
  go = [ e.golang.go ] ++ goTesting;
  goJetbrains = [ goland ] ++ goTesting; # UNFREE

  rust = [
    e.rust-lang.rust-analyzer # a THIN CLIENT: the analyzer binary comes from the devShell
    e.tamasfe.even-better-toml
    e.vadimcn.vscode-lldb
    e.fill-labs.dependi # UNFREE
  ];

  nix = [
    e.jnoortheen.nix-ide
  ];
}
