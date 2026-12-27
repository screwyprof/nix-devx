# What makes each vetted extension use the project's tools, one entry per language. Preferences are the consumer's.
#
# Two consumers, like ./_vscode-sets.nix: the adapter in ./_vscode.nix, and `flake.lib.vscodeSettings` for a home.
{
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
  # Extensions see a changed devShell only after a restart. In a remote window direnv reloads the whole window.
  direnv."direnv.restart.automatic" = true;
}
