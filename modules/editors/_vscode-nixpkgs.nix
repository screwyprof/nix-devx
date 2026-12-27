# nix-devx's OWN `nixpkgs-vscode`, for the consumer's platform: a consumer's nixpkgs or overlays cannot change what comes
# from it. The consumer's `pkgs` decides only the platform and whether unfree is allowed.
{ nixpkgs-vscode }:
consumerPkgs:
import nixpkgs-vscode {
  inherit (consumerPkgs.stdenv.hostPlatform) system;
  # Left out, an impure evaluation reads the user's own overlays.
  overlays = [ ];
  config = {
    allowUnfree = consumerPkgs.config.allowUnfree or false;
    allowUnfreePackages = consumerPkgs.config.allowUnfreePackages or [ ];
    allowlistedLicenses =
      consumerPkgs.config.allowlistedLicenses or consumerPkgs.config.whitelistedLicenses or [ ];
    allowUnfreePredicate = consumerPkgs.config.allowUnfreePredicate or (_: false);
  };
}
