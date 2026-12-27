# Which vetted extensions go with what. A PURE function of the catalog, deliberately not a flake-parts module, because
# it has two consumers that cannot share one:
#
#   modules/editors/_vscode.nix — the adapter, INSIDE a shell eval, gated on `languages.<x>.enable`
#   modules/flake-modules.nix   — `flake.lib.vscodeExtensionsFor`, for consumers with no shell eval
#                                 at all (a home-manager config picking extensions for a laptop)
#
# One definition, two faces. Duplicating it would mean the pairing drifts, which is the whole reason
# these lists live beside the toolchains rather than in someone's personal config.
catalog:
let
  vetted = map (
    id: catalog.${id} or (throw "nix-devx: ${id} is not in modules/editors/vscode-catalog.json")
  );

  # Work beside either Go engine.
  goTesting = [
    "ryanluker.vscode-coverage-gutters"
    "premparihar.gotestexplorer"
  ];
in
builtins.mapAttrs (_: vetted) {
  # Two engines for one language: pick ONE, both register themselves for Go files.
  go = [ "golang.go" ] ++ goTesting;
  goJetbrains = [ "jetbrains.goland-server" ] ++ goTesting; # UNFREE

  rust = [
    "rust-lang.rust-analyzer" # nixpkgs points it at its own analyzer; `editors.vscode.settings` at the devShell's
    "tamasfe.even-better-toml"
    "vadimcn.vscode-lldb"
    "fill-labs.dependi" # UNFREE
  ];

  nix = [ "jnoortheen.nix-ide" ];

  haskell = [
    "haskell.haskell"
    # The grammar. The marketplace pulls it in through the first one's extension pack; a nix-placed set does not.
    "haskell.language-haskell"
  ];

  scala = [
    "scalameta.metals"
    "scala-lang.scala" # the grammar, from Metals' extension pack
  ];

  ocaml = [ "ocamllabs.ocaml-platform" ];

  # No language module turns these two on: a repo pins its own Node, and VS Code has TypeScript built in. Both
  # linter and formatter run the repo's versions once installed; until then Prettier uses its bundled copy.
  typescript = [
    "dbaeumer.vscode-eslint"
    "esbenp.prettier-vscode"
  ];

  # Next to `typescript`, not instead of it.
  astro = [ "astro-build.astro-vscode" ];

  # Not languages: what the adapter adds by itself.
  direnv = [ "mkhl.direnv" ];
  errorlens = [ "usernamehw.errorlens" ];
  claude = [ "anthropic.claude-code" ];
}
