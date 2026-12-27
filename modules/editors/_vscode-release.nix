# VS Code itself: the app, and the server Remote-SSH needs on the other side. See docs/vscode-release.md.
{
  nixpkgs-vscode,
  releases ? builtins.fromJSON (builtins.readFile ./vscode-releases.json),
}:
let
  pinnedPkgs = import ./_vscode-nixpkgs.nix { inherit nixpkgs-vscode; };
  newest = builtins.head releases;
in
{
  app =
    consumerPkgs:
    let
      inherit (pinnedPkgs consumerPkgs) vscode;
    in
    if vscode.rev == newest.commit then
      vscode
    else
      throw "nix-devx: VS Code is pinned at ${newest.version}, but nixpkgs-vscode has ${vscode.version}";

  # Built with the pinned nixpkgs, not the consumer's, so homes on different nixpkgs share one copy.
  serverFiles =
    consumerPkgs:
    let
      pkgs = pinnedPkgs consumerPkgs;
      inherit (pkgs) lib;
      inherit (pkgs.stdenv.hostPlatform) system;

      arch =
        {
          aarch64-linux = "arm64";
          x86_64-linux = "x64";
        }
        .${system} or (throw "nix-devx: no VS Code server for ${system}, only for Linux");

      # No fixup, so the programs stay as Microsoft ships them. On NixOS they need nix-ld, as a downloaded server does.
      unpack =
        release: artifact:
        pkgs.runCommand "vscode-${artifact}-${release.version}" {
          src = pkgs.fetchurl {
            url = "https://update.code.visualstudio.com/commit:${release.commit}/${artifact}/stable";
            hash = release.hashes.${artifact};
          };
        };

      # With an old hash left in place, nix would take the old file from the store as the new release, so both check
      # which release they got. A wrong server is not replaced: Remote-SSH only looks whether one is there.
      server =
        release:
        unpack release "server-linux-${arch}" ''
          mkdir "$out"
          tar -xf "$src" -C "$out" --strip-components=1
          found="$(${lib.getExe pkgs.jq} -r .commit "$out/product.json")"
          if [ "$found" != ${release.commit} ] || ! [ -x "$out/bin/code-server" ]; then
            echo "nix-devx: expected the VS Code server ${release.commit}, the file has $found" >&2
            exit 1
          fi
        '';

      cli =
        release:
        unpack release "cli-alpine-${arch}" ''
          tar -xf "$src"
          found="$(HOME="$TMPDIR" ./code --version)"
          if [[ "$found" != *${release.commit}* ]]; then
            echo "nix-devx: expected the VS Code CLI ${release.commit}, the file is $found" >&2
            exit 1
          fi
          install -m 755 code "$out"
        '';

      # `force`: a home that VS Code has connected to before has real files here, and home-manager would refuse.
      files = release: {
        ".vscode-server/code-${release.commit}" = {
          source = cli release;
          force = true;
        };
        ".vscode-server/cli/servers/Stable-${release.commit}/server" = {
          source = server release;
          force = true;
        };
      };
    in
    lib.mergeAttrsList (map files releases);
}
