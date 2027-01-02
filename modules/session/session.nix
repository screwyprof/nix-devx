{ lib, flake-parts-lib, ... }:
let
  inherit (lib)
    mkOption
    types
    ;
in
{
  options.perSystem = flake-parts-lib.mkPerSystemOption (
    { config, pkgs, ... }:
    let
      # The other modules are optional: a project may import neither an editor nor Claude.
      vscode = config.editors.vscode or null;
      shared = import ../ai/_shared.nix { inherit lib; };
      chosen = kind: files: lib.filterAttrs (name: _: config.ai.${kind}.${name}.enable or false) files;

      files =
        lib.optionalAttrs (vscode != null && vscode.extensions != [ ]) {
          ".vscode-server/extensions" = "${vscode.extensionsDir}/share/vscode/extensions";
        }
        // lib.optionalAttrs (vscode != null && vscode.settings != { }) {
          ".vscode-server/data/Machine/settings.json" = pkgs.writeText "settings.json" (
            builtins.toJSON vscode.settings
          );
        }
        // lib.mapAttrs' (name: lib.nameValuePair ".claude/skills/${name}") (chosen "skills" shared.skills)
        // lib.mapAttrs' (name: lib.nameValuePair ".claude/agents/${name}.md") (
          chosen "agents" shared.agents
        );

      place = pkgs.writeShellApplication {
        name = "place-project-files";
        runtimeInputs = [ pkgs.coreutils ];
        # A file that cannot be placed must not keep the others out.
        bashOptions = [ "nounset" ];
        text = builtins.readFile ./place.sh;
      };
    in
    {
      options.session.devShell = mkOption {
        type = types.package;
        readOnly = true;
        description = "A shell that puts what this project brings into its home, when devbox starts it.";
      };

      config.session.devShell = pkgs.mkShellNoCC {
        # devbox sets DEVBOX_SESSION_START, and only for the shell it starts for the project itself. Without it, `nix
        # develop` on this flake would put the files into whatever home it is called from.
        shellHook = ''
          if [ -n "''${DEVBOX_SESSION_START:-}" ]; then
            # Not for a shell of another project opened inside this one.
            unset DEVBOX_SESSION_START
            ${lib.getExe place} ${pkgs.linkFarm "project-files" files} ${
              pkgs.writeText "project-targets" (
                lib.concatMapStrings (target: "${target}\n") (builtins.attrNames files)
              )
            } || echo "session: not everything this project brings is in the home" >&2
          fi
        '';
      };
    }
  );
}
