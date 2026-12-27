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
      cfg = config.languages.scala;
    in
    {
      options.languages.scala = {
        enable = mkEnableOption "Scala language tooling";

        devShell = mkOption {
          type = types.package;
          readOnly = true;
          description = "Scala development shell";
        };
      };

      config = mkIf cfg.enable {
        languages.scala.devShell = pkgs.mkShellNoCC {
          nativeBuildInputs = [
            pkgs.jdk # Metals runs its server on it
            pkgs.sbt
            pkgs.scala-cli
          ];

          shellHook = ''
            echo "Scala development environment loaded"
            echo "JDK: $(java --version | head -1)"
            echo ""
          '';
        };
      };
    }
  );
}
