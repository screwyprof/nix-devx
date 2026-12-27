# Applied with nix-devx's OWN `nixpkgs-vscode` (see flake-modules.nix).
{ nixpkgs-vscode, vscodeServerExtensions }:
{ lib, flake-parts-lib, ... }:
let
  inherit (lib)
    concatMap
    mergeAttrsList
    mkOption
    optionalAttrs
    optionals
    types
    ;
in
{
  # VS Code ADAPTER: maps this repo's language facts onto VS Code packaging.
  #
  # An adapter rather than a `languages.<x>.vscodeExtensions` option, because a language module knows
  # FACTS — Go's LSP is gopls — and `golang.go` is VS Code's PACKAGING of one. Editor lists inside
  # language modules would make every language module carry every editor's schema (marketplace
  # extensions here, a languages.toml stanza for Helix, packages for Emacs): N x M files, and language
  # authors learning editor formats they do not care about.
  #
  # Adapters make it N + M — a new editor is ONE file. The N x M facts are irreducible (`gopls ->
  # golang.go` is not computable) but they live per-editor. Note the asymmetry for whoever writes the
  # next one: Helix/Emacs/vim need the LSP BINARY plus a small stanza, and the binary is already in the
  # devShell, so those adapters are largely derivable. Only marketplace editors (VS Code, Zed) need a
  # hand-maintained table like ./_vscode-sets.nix.
  options.perSystem = flake-parts-lib.mkPerSystemOption (
    {
      config,
      pkgs,
      ...
    }:
    let
      # A consuming shell imports only the language modules it wants, so `languages.rust` may not exist
      # at all. `or false` guards the whole attrpath — no `options ?` probing, and it reads as the
      # question being asked: is this language enabled, if it is even present?
      enabled = name: config.languages.${name}.enable or false;
      cfg = config.editors.vscode;
      all = import ./_vscode-sets.nix (import ./_vscode-catalog.nix { inherit nixpkgs-vscode; } pkgs);
      sets = {
        inherit (all)
          rust
          nix
          haskell
          scala
          ocaml
          ;
        go =
          {
            official = all.go;
            jetbrains = all.goJetbrains;
          }
          .${cfg.go};
      };
      # Only what makes an extension use this shell's tools. Preferences are the consumer's.
      settings = {
        nix = {
          "[nix]"."editor.defaultFormatter" = "jnoortheen.nix-ide";
          "nix.enableLanguageServer" = true;
          "nix.serverSettings".nixd.formatting.command = [ "nixfmt" ];
        };
        # The shell supplies the tools, so no daily look for newer ones.
        go = {
          # Without this it downloads and builds either one when missing, without asking.
          "go.alternateTools" = {
            gopls = "gopls";
            golangci-lint = "golangci-lint";
          };
          # Works with version 2, which the shell has. "golangci-lint-v2" would mean a program of that name.
          "go.lintTool" = "golangci-lint";
          "go.toolsManagement.checkForUpdates" = "off";
          "go.survey.prompt" = false;
        };
        # Otherwise the first start asks how to get a server, and "Automatically" means GHCup, not this shell.
        haskell = {
          "haskell.serverExecutablePath" = "haskell-language-server-wrapper";
          "haskell.manageHLS" = "PATH";
          "haskell.upgradeGHCup" = false;
        };
        ocaml = {
          # Any other kind can install a server, for a dune package project without asking.
          "ocaml.sandbox".kind = "global";
          # Listing dune's tasks runs dune on the project.
          "ocaml.dune.autoDetect" = false;
        };
        # Otherwise it downloads a launcher nobody verifies, and its server from Maven.
        scala."metals.customServerLauncher" = "metals";
        rust = {
          "[rust]"."editor.defaultFormatter" = "rust-lang.rust-analyzer";
          "rust-analyzer.check.command" = "clippy";
          # nixpkgs points the extension at its own analyzer, which a custom `languages.rust.toolchain` may not match.
          "rust-analyzer.server.path" = "rust-analyzer";
        };
      };
    in
    {
      options.editors.vscode = {
        direnv.enable = mkOption {
          type = types.bool;
          # Off fails silently: language extensions with no devShell behind them, which surfaces as
          # "cargo: No such file or directory". On is at worst one inert extension.
          default = true;
          description = ''
            Include `mkhl.direnv`, which loads this devShell into the extension host.
            Turn off when the shell reaches the editor another way.
          '';
        };

        errorlens.enable = mkOption {
          type = types.bool;
          # PRESENTATIONAL, unlike direnv above — nothing fails without it. On by default because every
          # language module here supplies an LSP, and this is what makes those diagnostics visible
          # without hovering each one; a shell that enables a language and then cannot see its errors
          # inline is the surprising default, not the other way round.
          default = true;
          description = ''
            Include `usernamehw.errorlens`, which renders diagnostics inline beside the code.
            Turn off to keep diagnostics in the Problems panel only.
          '';
        };

        go = mkOption {
          type = types.enum [
            "official"
            "jetbrains"
          ];
          default = "official";
          description = ''
            Which Go extension `languages.go.enable` brings: `golang.go` (gopls) or GoLand's
            `JetBrains.goland-server`. One or the other, because they conflict.
          '';
        };

        extensions = mkOption {
          type = types.listOf types.package;
          readOnly = true;
          description = ''
            VS Code extensions implied by the languages enabled in this shell, plus the
            editor-core ones (direnv, errorlens).

            READ-ONLY and inert: enabling a language yields a toolchain, never an installed extension.
            A consumer opts in explicitly (a devbox session flake composes this into its declared set),
            so a headless shell that wants only the toolchain carries no extension closure — and none
            of the unfree ones reach anyone who did not ask for an editor.
          '';
        };

        settings = mkOption {
          type = types.attrsOf types.anything;
          readOnly = true;
          description = ''
            VS Code settings the extensions above need to use this shell's tools. Inert like `extensions`.
            Override with `config.editors.vscode.settings // { … }`, which replaces a nested value whole.
          '';
        };

        extensionsDir = mkOption {
          type = types.package;
          readOnly = true;
          description = ''
            The same set, PACKAGED as a directory a consumer places verbatim — the extension
            directories plus the `extensions.json` the server needs. Place
            `''${extensionsDir}/share/vscode/extensions`.

            Prefer this over composing `extensions` by hand. A bare `buildEnv` of the list omits the
            manifest, and a read-only extensions dir without one fails outright rather than degrading —
            which is why every consumer that hand-wrapped the list produced a broken directory.

            Still inert: building the option costs nothing until something places it.
          '';
        };
      };

      # mkhl.direnv loads the devShell into the extension host; without it the language
      # extensions below have no binaries.
      config.editors.vscode.extensions =
        optionals cfg.direnv.enable all.direnv
        ++ optionals cfg.errorlens.enable all.errorlens
        ++ optionals (config.ai.claude.enable or false) all.claude
        ++ concatMap (name: optionals (enabled name) sets.${name}) (builtins.attrNames sets);

      # Extensions see a changed devShell only after a restart. In a remote window direnv reloads the whole window.
      config.editors.vscode.settings =
        optionalAttrs cfg.direnv.enable { "direnv.restart.automatic" = true; }
        // mergeAttrsList (
          map (name: optionalAttrs (enabled name) settings.${name}) (builtins.attrNames settings)
        );

      config.editors.vscode.extensionsDir = vscodeServerExtensions {
        inherit pkgs;
        exts = cfg.extensions;
      };
    }
  );
}
