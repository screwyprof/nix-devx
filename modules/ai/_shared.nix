# The shared skills and agents by name, and one option for each. A new directory in ./skills or a new file in ./agents is
# all it takes to add one; a project that names one that is not there gets an unknown-option error.
{ lib }:
let
  directories = lib.filterAttrs (_: type: type == "directory") (builtins.readDir ./skills);
  markdown = lib.filter (lib.hasSuffix ".md") (builtins.attrNames (builtins.readDir ./agents));
in
rec {
  skills = lib.mapAttrs (name: _: ./skills + "/${name}") directories;
  agents = lib.genAttrs' markdown (
    file: lib.nameValuePair (lib.removeSuffix ".md" file) (./agents + "/${file}")
  );

  # defaults: which are on by default, from { skill = name: bool; agent = name: bool; }.
  options =
    defaults:
    let
      option = kind: name: _: {
        enable = lib.mkOption {
          # Several modules may contribute to one home. It gets what any of them turns on.
          type = lib.types.boolByOr;
          default = defaults.${kind} name;
          defaultText = lib.literalMD "see docs/skills.md";
          description = "Whether to install the shared `${name}` ${kind}.";
        };
      };
    in
    {
      skills = lib.mapAttrs (option "skill") skills;
      agents = lib.mapAttrs (option "agent") agents;
    };
}
