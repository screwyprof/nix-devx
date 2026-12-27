# The vetted VS Code extensions: `vscode-catalog.json` says which, this builds exactly those.
# See docs/vscode-catalog.md.
#
# Applied with nix-devx's OWN `nixpkgs-vscode` (see flake-modules.nix), so a consumer's nixpkgs or overlays cannot
# change what is installed. The consumer's `pkgs` decides only the platform and whether unfree is allowed.
{
  nixpkgs-vscode,
  entries ? builtins.fromJSON (builtins.readFile ./vscode-catalog.json),
}:
consumerPkgs:
let
  inherit (consumerPkgs.stdenv.hostPlatform) system;
  pkgs = import nixpkgs-vscode {
    inherit system;
    # Left out, an impure evaluation reads the user's own overlays.
    overlays = [ ];
    config = {
      allowUnfree = consumerPkgs.config.allowUnfree or false;
      allowUnfreePredicate = consumerPkgs.config.allowUnfreePredicate or (_: false);
    };
  };
  inherit (pkgs) lib;

  fromMarketplace =
    id: args:
    (pkgs.vscode-utils.extensionFromVscodeMarketplace (
      {
        publisher = lib.head (lib.splitString "." id);
        name = lib.last (lib.splitString "." id);
        inherit (entries.${id}) version;
      }
      // args
    )).overrideAttrs
      (old: {
        # With an old hash left in place, nix would take the old file from the store as the new version.
        postPatch = (old.postPatch or "") + ''
          found="$(${lib.getExe pkgs.jq} -r '"\(.publisher).\(.name) \(.version)" | ascii_downcase' package.json)"
          if [ "$found" != ${lib.escapeShellArg "${id} ${lib.toLower entries.${id}.version}"} ]; then
            echo "nix-devx: expected ${id} ${entries.${id}.version}, the file is $found" >&2
            exit 1
          fi
        '';
        meta =
          (old.meta or { })
          // lib.optionalAttrs (entries.${id}.unfree or false) { license = lib.licenses.unfree; };
      });

  # GoLand's engine: one VSIX per platform, bundling a JetBrains backend and its own Java runtime.
  goland =
    id:
    (fromMarketplace id (
      {
        publisher = "JetBrains";
      }
      // entries.${id}.platforms.${system} or (throw "nix-devx: ${id} is not pinned for ${system}")
    )).overrideAttrs
      (old: {
        # On every start it `chmod 0755`s its server launcher, which a read-only store refuses. So the call is
        # removed, and `restarter`, which ships without the bit, gets it here.
        postPatch = (old.postPatch or "") + ''
          chmod +x server/bin/restarter
          substituteInPlace out/dist/extension.js --replace-fail \
            '"win32"!==external_node_os_namespaceObject.platform()&&(0,external_fs_.chmodSync)(t,493),t}' \
            ' t}'
        '';
      });

  build =
    id: entry:
    if entry ? platforms then
      goland id
    else if entry ? hash then
      fromMarketplace id { inherit (entry) hash; }
    else
      let
        ext = lib.getAttrFromPath (lib.splitString "." id) pkgs.vscode-extensions;
      in
      if ext.version == entry.version then
        ext
      else
        throw "nix-devx: ${id} is vetted at ${entry.version}, but nixpkgs-vscode has ${ext.version}";
in
lib.mapAttrs build entries
