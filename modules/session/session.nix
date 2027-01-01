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

      unit =
        name: process:
        pkgs.writeText "${name}.service" (
          lib.generators.toINI { listsAsDuplicateKeys = true; } {
            Unit = rec {
              Description = "${name}, a process of this project";
              After = map (other: "${other}.service") process.after;
              Wants = After;
            };
            Service = {
              ExecStart = pkgs.writeShellScript name process.exec;
              Restart = "on-failure";
              RestartSec = 5;
              WorkingDirectory = "%h";
            }
            // process.serviceConfig
            // {
              Environment = [
                "PATH=${
                  lib.makeBinPath (
                    process.path
                    ++ [
                      pkgs.coreutils
                      pkgs.findutils
                      pkgs.gnugrep
                      pkgs.gnused
                    ]
                  )
                }"
              ]
              ++ lib.toList (process.serviceConfig.Environment or [ ]);
            };
          }
        );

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
        // lib.concatMapAttrs (name: process: {
          ".config/systemd/user/${name}.service" = unit name process;
          ".config/systemd/user/default.target.wants/${name}.service" = unit name process;
        }) config.processes;

      place = pkgs.writeShellApplication {
        name = "place-project-files";
        runtimeInputs = [ pkgs.coreutils ];
        # A file that cannot be placed must not keep the others out.
        bashOptions = [ "nounset" ];
        text = builtins.readFile ./place.sh;
      };
    in
    {
      options.processes = mkOption {
        default = { };
        description = "Programs that run as long as the project's cage does, each as a systemd user service.";
        type = types.attrsOf (
          types.submodule {
            options = {
              exec = mkOption {
                type = types.lines;
                description = "The bash script to run. It stays in the foreground.";
              };
              path = mkOption {
                type = types.listOf types.package;
                default = [ ];
                description = "Packages whose programs the script uses. It does not see the shell's.";
              };
              after = mkOption {
                type = types.listOf (types.enum (builtins.attrNames config.processes));
                default = [ ];
                description = "Processes to start before this one.";
              };
              serviceConfig = mkOption {
                type = types.attrsOf types.anything;
                default = { };
                example = {
                  Restart = "always";
                };
                description = "More settings for the `[Service]` section, or others than the defaults.";
              };
            };
          }
        );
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
            ${lib.getExe place} ${pkgs.linkFarm "project-files" files} ${
              pkgs.writeText "project-targets" (
                lib.concatMapStrings (target: "${target}\n") (builtins.attrNames files)
              )
            } || echo "session: not everything this project brings is in the home" >&2
        ''
        + lib.optionalString (config.processes != { }) ''
          if [ "''${DEVBOX_SUBSTRATE:-}" = native ]; then
            echo "session: processes start only in a cage, so this project's do not run: ${lib.concatStringsSep ", " (builtins.attrNames config.processes)}" >&2
          fi
        ''
        + ''
          fi
        '';
      };
    }
  );
}
