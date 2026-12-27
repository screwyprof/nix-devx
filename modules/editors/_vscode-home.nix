# A home-manager module: the VS Code SERVER side of a home, for Remote-SSH.
#
# Whoever contributes to a home, a person's taste or a project's toolchain, sets the same options and they merge. A
# home has one extensions directory and one settings file, so two modules writing those files could not coexist.
#
# The extensions are ONE symlink, not a link per extension. Per-extension links would let an ad-hoc
# `--install-extension` succeed, but home-manager prunes only what it placed, so that install would survive every
# rebuild undeclared. The cost: such an install fails with `EACCES`.
{ vscodeServerExtensions }:
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.editors.vscode;
in
{
  options.editors.vscode = {
    # Off by default: home-manager aborts the whole activation where a real file or directory stands at either path
    # below, and a home VS Code has connected to without this module has at least the extensions directory.
    enable = lib.mkEnableOption "the declared VS Code extensions and settings in this home";

    extensions = lib.mkOption {
      type = lib.types.listOf lib.types.package;
      default = [ ];
      description = "VS Code extensions for this home. Lists from several modules are joined.";
    };

    settings = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      description = ''
        Remote machine settings. Several modules merge per key, so use `lib.mkDefault` for what a project may
        override.
      '';
    };
  };

  config.home.file = lib.mkIf cfg.enable {
    ".vscode-server/extensions" = lib.mkIf (cfg.extensions != [ ]) {
      source = "${
        vscodeServerExtensions {
          inherit pkgs;
          exts = cfg.extensions;
        }
      }/share/vscode/extensions";
    };
    ".vscode-server/data/Machine/settings.json" = lib.mkIf (cfg.settings != { }) {
      text = builtins.toJSON cfg.settings;
    };
  };
}
