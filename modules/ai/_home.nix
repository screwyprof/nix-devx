# A home-manager module: places the shared skills and agents a home turns on where Claude Code looks for them. Another
# coding agent would be another place to put the same skills.
{ config, lib, ... }:
let
  shared = import ./_shared.nix { inherit lib; };
  cfg = config.ai;
  place =
    chosen: files: target:
    lib.mapAttrs' (name: source: lib.nameValuePair (target name) { inherit source; }) (
      lib.filterAttrs (name: _: chosen.${name}.enable) files
    );
in
{
  options.ai = shared.options {
    skill = _: false;
    agent = _: false;
  };

  config.home.file =
    place cfg.skills shared.skills (name: ".claude/skills/${name}")
    // place cfg.agents shared.agents (name: ".claude/agents/${name}.md");
}
