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

      # NixOS turns the services into units: its options and escaping, and no system is built.
      units =
        (pkgs.nixos {
          systemd.user.services = lib.mapAttrs (
            _: service:
            { config, ... }:
            {
              imports = [ service ];
              # One with a schedule is started by its timer.
              wantedBy = lib.mkIf (config.startAt == [ ]) (lib.mkDefault [ "default.target" ]);
              serviceConfig = {
                Restart = lib.mkDefault "on-failure";
                RestartSec = lib.mkDefault 5;
                WorkingDirectory = lib.mkDefault "%h";
              };
            }
          ) config.session.services;
        }).config.systemd.user.units;
      serviceNames = builtins.attrNames config.session.services;

      # Where systemd looks for the units of a service, and for what wants them, as NixOS lays them out.
      unitFiles =
        name:
        let
          own = lib.filterAttrs (file: _: file == "${name}.service" || file == "${name}.timer") units;
          enabled = builtins.attrNames (lib.filterAttrs (_: unit: unit.enable) own);
          # systemd refuses some units only when it starts them, where nobody looks. So it checks them here.
          checked = pkgs.runCommand "units-${name}" { nativeBuildInputs = [ pkgs.systemd ]; } ''
            mkdir $out
            ln -s ${toString (lib.mapAttrsToList (file: unit: "${unit.unit}/${file}") own)} $out
            export XDG_RUNTIME_DIR=$TMPDIR HOME=$TMPDIR
            cd $out
            for unit in ${toString enabled}; do
              # Only what it says about this unit, not about the machine that builds it. A program outside the store is
              # not here, but may be in the cage.
              { systemd-analyze --user --man=no --generators=no --recursive-errors=no verify $PWD/$unit 2>&1 || true; } |
                awk -v unit=$unit '
                  /is not executable: No such file/ && !/Command \/nix\/store\// { next }
                  index($0, unit) { print; bad = 1 }
                  END { exit bad }
                ' >&2 || { echo 'session.services.${name}: systemd complains about this unit' >&2; exit 1; }
            done
          '';
          links =
            file: unit:
            let
              under = kind: map (target: "${target}.${kind}/${file}");
            in
            [ file ]
            ++ unit.aliases
            ++ under "wants" unit.wantedBy
            ++ under "requires" unit.requiredBy
            ++ under "upholds" unit.upheldBy;
        in
        lib.throwIf (builtins.match "[a-zA-Z0-9_.-]+" name == null)
          "session.services.\"${name}\": a name has only letters, digits, and the characters _ . -"
          lib.concatMapAttrs
          (
            file: unit:
            lib.genAttrs' (links file unit) (
              link: lib.nameValuePair ".config/systemd/user/${link}" "${checked}/${file}"
            )
          )
          own;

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
        # There is no systemd to run them on a Mac, and none to build them with.
        // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux (
          lib.mergeAttrsList (map unitFiles serviceNames)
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
