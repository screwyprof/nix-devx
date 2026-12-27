{
  description = "Templates for devbox session flakes";

  # Its own flake, so these personal templates stay out of nix-devx's public list.
  outputs = _: {
    templates = {
      go = {
        path = ./templates/go;
        description = "Session flake for a Go project in a devbox cage";
      };
      nix = {
        path = ./templates/nix;
        description = "Session flake for a Nix project in a devbox cage";
      };
      rust = {
        path = ./templates/rust;
        description = "Session flake for a Rust project in a devbox cage";
      };
    };
  };
}
