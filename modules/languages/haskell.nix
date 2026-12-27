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
      cfg = config.languages.haskell;
    in
    {
      options.languages.haskell = {
        enable = mkEnableOption "Haskell language tooling";

        devShell = mkOption {
          type = types.package;
          readOnly = true;
          description = "Haskell development shell";
        };
      };

      config = mkIf cfg.enable {
        languages.haskell.devShell = pkgs.mkShellNoCC {
          nativeBuildInputs = [
            pkgs.ghc
            pkgs.cabal-install
            pkgs.haskell-language-server
          ];

          shellHook = ''
            echo "Haskell development environment loaded"
            echo "GHC: $(ghc --numeric-version)"
            echo ""
          '';
        };
      };
    }
  );
}
