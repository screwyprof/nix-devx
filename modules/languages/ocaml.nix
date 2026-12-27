{ lib, flake-parts-lib, ... }:
let
  inherit (lib)
    mkEnableOption
    mkIf
    mkOption
    types
    ;
in
{
  options.perSystem = flake-parts-lib.mkPerSystemOption (
    { config, pkgs, ... }:
    let
      cfg = config.languages.ocaml;
    in
    {
      options.languages.ocaml = {
        enable = mkEnableOption "OCaml language tooling";

        devShell = mkOption {
          type = types.package;
          readOnly = true;
          description = "OCaml development shell";
        };
      };

      config = mkIf cfg.enable {
        languages.ocaml.devShell = pkgs.mkShellNoCC {
          nativeBuildInputs = [
            pkgs.stdenv.cc # ocamlopt assembles and links with it; a mkShellNoCC consumer has none
            pkgs.ocamlPackages.ocaml
            pkgs.ocamlPackages.dune_3
            pkgs.ocamlPackages.findlib # its setup hook lets dune find libraries from nixpkgs
            pkgs.ocamlPackages.ocaml-lsp
            pkgs.ocamlPackages.ocamlformat
          ];

          shellHook = ''
            echo "OCaml development environment loaded"
            echo "OCaml: $(ocaml -version)"
            echo ""
          '';
        };
      };
    }
  );
}
