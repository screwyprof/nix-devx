{
  lib,
  self,
  inputs,
  flake-parts-lib,
  ...
}:
{
  flake.flakeModules = {
    languages-go = import ./languages/go.nix;
    languages-rust = import ./languages/rust.nix;
    languages-nix = import ./languages/nix.nix;
    languages-haskell = import ./languages/haskell.nix;
    languages-scala = import ./languages/scala.nix;
    languages-ocaml = import ./languages/ocaml.nix;
    ai-bmad-method = import ./ai/bmad-method.nix;
    ai-claude = flake-parts-lib.importApply ./ai/_claude.nix { inherit (inputs) nixpkgs-master; };
    # Editor ADAPTERS: one per editor, mapping this repo's language facts onto that editor's packaging.
    # Kept out of the language modules so adding Helix/Emacs/Zed is one new file, not an option in every
    # language module (N + M, not N x M).
    editors-vscode = flake-parts-lib.importApply ./editors/_vscode.nix {
      inherit (inputs) nixpkgs-vscode;
      inherit (self.lib) vscodeServerExtensions;
    };
  };

  # The claude wrapper the `ai-claude` shells run, for a consumer with no shell — a home-manager config.
  #
  #   inputs.nix-devx.lib.mkClaude { inherit pkgs; tokenFile = "…"; }  ->  a package providing `claude`
  flake.lib.mkClaude = import ./ai/_mk-claude.nix { inherit (inputs) nixpkgs-master; };

  # The same language -> extension table the vscode adapter uses, exposed for consumers that have no
  # shell eval to hang it off — a home-manager config choosing extensions for a laptop, or a devbox
  # session flake composing a per-project set. Takes pkgs, returns one list per language;
  # `go` and `goJetbrains` conflict, so take one.
  #
  #   inputs.nix-devx.lib.vscodeExtensionsFor pkgs  ->  { go = [...]; goJetbrains = [...]; … }
  flake.lib.vscodeExtensionsFor =
    pkgs: import ./editors/_vscode-sets.nix (self.lib.vscodeCatalog pkgs);

  # Every vetted extension by its lower-case id, for one that belongs to no list above.
  #
  #   (inputs.nix-devx.lib.vscodeCatalog pkgs)."dracula-theme.theme-dracula"
  flake.lib.vscodeCatalog = import ./editors/_vscode-catalog.nix { inherit (inputs) nixpkgs-vscode; };

  # The same extensions, PACKAGED as a directory a consumer can place verbatim — the extension dirs plus
  # the `extensions.json` the server needs.
  #
  #   inputs.nix-devx.lib.vscodeServerExtensions { inherit pkgs; exts = [ … ]; }
  #     -> a derivation; place "${it}/share/vscode/extensions"
  #
  # WHY PACKAGED HERE rather than by each consumer. Every devbox session flake currently hand-wraps the
  # list in its own `buildEnv`, identically, and every one of them omits the manifest — because a bare
  # `buildEnv` of extensions has no reason to know about it. That omission is not cosmetic: a read-only
  # extensions dir WITHOUT `extensions.json` fails outright ("Unable to read file … extensions.json"),
  # where one WITH it serves fine. Measured against code-server 1.129.1, including a real workbench
  # connect. Knowing that is editor knowledge, so it belongs in this repo and not in the consumer's.
  #
  # The manifest is GENERATED, never hand-written, and it is what makes a REMOVAL take effect: the server
  # rebuilds its index only when the file is ABSENT, so a stale one leaves a dropped extension listed as
  # `isValid: false`, warning on every connect. Replacing the manifest together with the directory means
  # that state cannot arise.
  flake.lib.vscodeServerExtensions =
    { pkgs, exts }:
    pkgs.buildEnv {
      name = "vscode-server-extensions";
      paths = exts ++ [
        (pkgs.writeTextFile {
          name = "vscode-server-extensions-json";
          text = pkgs.vscode-utils.toExtensionJson exts;
          destination = "/share/vscode/extensions/extensions.json";
        })
      ];
    };

  # The same packaged dir, wrapped as a HOME-MANAGER MODULE — for a consumer that is extended with a
  # fragment rather than handed a path.
  #
  #   inputs.nix-devx.lib.vscodeServerHomeModule { inherit pkgs; exts = [ … ]; }
  #     -> a module setting home.file.".vscode-server/extensions"
  #
  # WHY A MODULE and not just the path. A generic home cannot be given per-project content by an attribute
  # — an attrpath takes no argument — so the seam is `extendModules`, which takes MODULES. It also spares
  # the home being EXTENDED from naming `.vscode-server/extensions` itself.
  #
  # ONE symlink, not per-entry links. Per-entry would let an ad-hoc `--install-extension` succeed, but
  # home-manager prunes only what it managed, so that install is never tracked and survives every rebuild
  # as undeclared drift. The cost of this direction is that such an install fails hard (`EACCES`, then an
  # unhandled `Extract` exception) — the same cost the operator's client already pays with
  # `mutableExtensionsDir = false`.
  flake.lib.vscodeServerHomeModule =
    { pkgs, exts }:
    {
      home.file.".vscode-server/extensions".source = "${
        self.lib.vscodeServerExtensions { inherit pkgs exts; }
      }/share/vscode/extensions";
    };

  flake.templates = {
    go = {
      path = ./../templates/go;
      description = "Go development environment with linting and hooks";
    };

    rust = {
      path = ./../templates/rust;
      description = "Rust development environment with cargo extensions";
    };

    nix = {
      path = ./../templates/nix;
      description = "Nix development environment with formatting and linting";
    };

    claude = {
      path = ./../templates/claude;
      description = "Claude Code environment with MCP servers";
    };

    claude-unrestricted = {
      path = ./../shells/claude-unrestricted;
      description = "Claude Code environment with MCP servers (unrestricted)";
    };
  };
}
