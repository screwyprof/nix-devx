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
      # The other modules are optional: a project that only runs a service imports neither an editor nor Claude.
      vscode = config.editors.vscode or null;
      shared = import ../ai/_shared.nix { inherit lib; };
      chosen = kind: files: lib.filterAttrs (name: _: config.ai.${kind}.${name}.enable or false) files;

      # NixOS turns the services into units: its options, checks and escaping, and no system is built.
      units =
        (pkgs.nixos {
          systemd.user.services = lib.mapAttrs (_: service: _: {
            imports = [ service ];
            wantedBy = lib.mkDefault [ "default.target" ];
            serviceConfig = {
              Restart = lib.mkDefault "on-failure";
              RestartSec = lib.mkDefault 5;
              WorkingDirectory = lib.mkDefault "%h";
            };
          }) config.session.services;
        }).config.systemd.user.units;
      serviceNames = builtins.attrNames config.session.services;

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
        )
        // lib.mergeAttrsList (
          map (
            name:
            let
              unit = units."${name}.service";
            in
            lib.genAttrs' ([ "" ] ++ map (target: "${target}.wants/") unit.wantedBy) (
              dir: lib.nameValuePair ".config/systemd/user/${dir}${name}.service" "${unit.unit}/${name}.service"
            )
          ) serviceNames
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
      options.session.services = mkOption {
        type = types.attrsOf types.deferredModule;
        default = { };
        example = lib.literalExpression ''
          {
            web = {
              path = [ pkgs.my-server ];
              script = "exec my-server --port 8000";
            };
          }
        '';
        description = ''
          Programs that run as long as the project's cage does. The options are those of NixOS's
          `systemd.user.services.<name>`. By default a service starts with the cage, in the home directory, and again
          after a crash.
        '';
      };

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
        ''
        + lib.optionalString (config.session.services != { }) ''
          if [ "''${DEVBOX_SUBSTRATE:-}" = native ]; then
            echo "session: services start only in a cage, so this project's do not run: ${lib.concatStringsSep ", " serviceNames}" >&2
          fi
        ''
        + ''
          fi
        '';
      };
    }
  );
}
