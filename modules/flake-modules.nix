{
  lib,
  self,
  inputs,
  flake-parts-lib,
  ...
}:
let
  vscodeRelease = import ./editors/_vscode-release.nix { inherit (inputs) nixpkgs-vscode; };
in
{
  flake.flakeModules = {
    languages-go = import ./languages/go.nix;
    languages-rust = import ./languages/rust.nix;
    languages-nix = import ./languages/nix.nix;
    languages-haskell = import ./languages/haskell.nix;
    languages-scala = import ./languages/scala.nix;
    languages-ocaml = import ./languages/ocaml.nix;
    ai-bmad-method = import ./ai/bmad-method.nix;
    ai-claude = flake-parts-lib.importApply ./ai/_claude.nix { inherit (inputs) nixpkgs-claude; };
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
  flake.lib.mkClaude = import ./ai/_mk-claude.nix { inherit (inputs) nixpkgs-claude; };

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

  # VS Code itself, at the pinned release: the app for the machine you sit at, and the files for `home.file` that keep
  # Remote-SSH from downloading a server into a home it connects to. The two only work together at the same release.
  #
  #   inputs.nix-devx.lib.vscode pkgs             ->  the package, for `programs.vscode.package`
  #   inputs.nix-devx.lib.vscodeServerFiles pkgs  ->  { ".vscode-server/…" = { source = …; force = true; }; … }
  flake.lib.vscode = vscodeRelease.app;
  flake.lib.vscodeServerFiles = vscodeRelease.serverFiles;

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
    let
      # Two modules may bring the same one; the manifest must list it once.
      unique = pkgs.lib.unique exts;
    in
    pkgs.buildEnv {
      name = "vscode-server-extensions";
      paths = unique ++ [
        (pkgs.writeTextFile {
          name = "vscode-server-extensions-json";
          text = pkgs.vscode-utils.toExtensionJson unique;
          destination = "/share/vscode/extensions/extensions.json";
        })
      ];
    };

  # What makes those extensions use the project's tools, by the same names. An attrset, not a function: no packages.
  #
  #   with inputs.nix-devx.lib.vscodeSettings; direnv // nix // rust
  flake.lib.vscodeSettings = import ./editors/_vscode-settings.nix;

  # The home-manager side: `editors.vscode.{enable,extensions,settings}` in a home that Remote-SSH connects to.
  flake.homeModules.editors-vscode = {
    # Lets a project import it into a home that already has it. Without a key the options would be declared twice.
    key = "nix-devx#homeModules.editors-vscode";
    imports = [
      (flake-parts-lib.importApply ./editors/_vscode-home.nix {
        inherit (self.lib) vscodeServerExtensions;
      })
    ];
  };

  # The shared skills and agents in a home: `ai.skills.<name>.enable` and `ai.agents.<name>.enable`.
  flake.homeModules.ai = {
    key = "nix-devx#homeModules.ai";
    imports = [ ./ai/_home.nix ];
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
