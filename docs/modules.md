# Modules Reference

nix-devx provides flake-parts modules for development environments.

```nix
{
  inputs = {
    nix-devx.url = "github:screwyprof/nix-devx";
    nix-devx.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = inputs@{ flake-parts, nix-devx, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [
        nix-devx.flakeModules.languages-go
        nix-devx.flakeModules.ai-claude
      ];
      # ...
    };
}
```

## Language Modules

`hooks` needs `git-hooks.nix`'s flake module, and `config.pre-commit.devShell` in your shell's `inputsFrom`. Without the
second, the hooks run in `nix flake check` but not on commit. That check has no network, so golangci-lint and clippy
fail there once the project has a dependency that is not vendored: set `pre-commit.check.enable = false`, and the hooks
run on commit only. Ignore `.pre-commit-config.yaml` in git: it is generated.
The templates do all of this.

### languages-go

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `enable` | bool | false | Enable Go tooling |
| `package` | package | `pkgs.go` | Go toolchain; every tool below is built with it (e.g. `pkgs.go_1_26`) |
| `hooks` | bool | false | Enable pre-commit hooks |
| `formatters` | bool | false | Enable treefmt formatters (needs `treefmt-nix`'s flake module) |
| `gopath` | str | `$XDG_DATA_HOME/go` | GOPATH for module cache |

**Provides:** `languages.go.devShell`

**Tools:** go, gopls, delve, gotools, golangci-lint, gofumpt, golines, gci — all built with `package`; `GOTOOLCHAIN=local`

Delve needs C built without optimization, so this shell turns off C hardening. That also applies to any shell that
includes it through `inputsFrom`.

**Hooks:** gofumpt, golangci-lint

**Formatters:** gofumpt, and those that `formatters` in your `.golangci.yml` turns on. Other Go modules
inside `srcDir` are formatted too. `nix fmt` applies no lint fixes: linting needs the project's dependencies, which
`nix flake check` cannot download. The hooks lint on commit; to apply fixes, run
`golangci-lint run --fix` yourself.

---

### languages-rust

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `enable` | bool | false | Enable Rust tooling |
| `hooks` | bool | false | Enable pre-commit hooks |
| `formatters` | bool | false | Enable treefmt formatters (needs `treefmt-nix`'s flake module) |
| `cargoHome` | str | `$XDG_DATA_HOME/cargo` | CARGO_HOME, unless it is already set |
| `toolchain` | nullOr package | null | Custom toolchain |

**Provides:** `languages.rust.devShell`

**Tools:** rustc, cargo, bacon, cargo-edit, cargo-audit, cargo-nextest, cargo-watch, lcov, and a C compiler to link with if the shell has none

**Hooks:** cargo fmt, clippy

---

### languages-nix

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `enable` | bool | false | Enable Nix tooling |
| `hooks` | bool | false | Enable pre-commit hooks |
| `formatters` | bool | false | Enable treefmt formatters (needs `treefmt-nix`'s flake module) |

**Provides:** `languages.nix.devShell`, `formatter`

**Tools:** nixfmt, statix, deadnix

**Hooks:** nixfmt, statix, deadnix, nil, flake-checker

---

### languages-haskell

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `enable` | bool | false | Enable Haskell tooling |

**Provides:** `languages.haskell.devShell`

**Tools:** ghc, cabal, haskell-language-server

---

### languages-scala

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `enable` | bool | false | Enable Scala tooling |

**Provides:** `languages.scala.devShell`

**Tools:** jdk, sbt, scala-cli

**VS Code:** Metals downloads its language server on first use.

---

### languages-ocaml

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `enable` | bool | false | Enable OCaml tooling |

**Provides:** `languages.ocaml.devShell`

**Tools:** ocaml, dune, findlib, ocaml-lsp, ocamlformat, a C compiler

---

## Editor Modules

### editors-vscode

Maps the languages a shell enables onto VS Code extensions and settings. Nothing is installed until a consumer places
the result.

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `go` | `"official"` or `"jetbrains"` | `"official"` | Go extension: `golang.go`, or GoLand's `JetBrains.goland-server` (unfree) |
| `direnv.enable` | bool | true | Include `mkhl.direnv` |
| `errorlens.enable` | bool | true | Include `usernamehw.errorlens` |

**Provides:** `editors.vscode.extensions` (the list), `editors.vscode.extensionsDir` (the same set, packaged),
`editors.vscode.settings`

`settings` holds only what makes the extensions use the shell's tools (Nix, Go, Rust, Haskell, OCaml,
Scala, direnv). Place it together with the extensions:

- Without it, the Haskell extension asks on first start how to get a server.
- Without it, the Go extension installs a missing `gopls` without asking.
- With it, VS Code restarts the extensions without asking when the dev shell changes. A remote window reloads.
- A custom Rust toolchain must include `rust-analyzer`, `clippy` and `rustfmt`.

TypeScript (ESLint, Prettier) and Astro have extensions but no language module. Take them from the library:
`with inputs.nix-devx.lib.vscodeExtensionsFor pkgs; typescript ++ astro`.

To add an extension or change a setting for one project, set it beside the languages. `pkgs` needs `allowUnfree` for some
extensions:

```nix
languages.rust.enable = true;
editors.vscode.extensions = [ (inputs.nix-devx.lib.vscodeCatalog pkgs)."jebbs.plantuml" ];
editors.vscode.settings."rust-analyzer.check.command" = "check";
```

The two Go extensions conflict, so a project picks one:

```nix
languages.go.enable = true;
editors.vscode.go = "jetbrains";
```

**Outside a shell:** `nix-devx.lib.vscodeExtensionsFor pkgs` returns the lists `go`, `goJetbrains`, `rust`, `nix`,
`haskell`, `scala`, `ocaml`, `typescript` and `astro`, and what the shell adds by itself: `direnv`, `errorlens` and
`claude`. Take `go` or `goJetbrains`, not both. The settings that go with them are in
`nix-devx.lib.vscodeSettings`: `nix`, `go`, `rust`, `haskell`, `ocaml`, `scala` and `direnv`.

**In a home:** `nix-devx.homeModules.editors-vscode` is a home-manager module for a home that VS Code opens through
Remote-SSH. It places the extensions and the settings there:

```nix
imports = [ inputs.nix-devx.homeModules.editors-vscode ];
editors.vscode = {
  enable = true;
  extensions = with inputs.nix-devx.lib.vscodeExtensionsFor pkgs; direnv ++ nix;
  settings = with inputs.nix-devx.lib.vscodeSettings; direnv // nix;
};
```

Several modules can set these options and they merge. Before turning it on in a home VS Code has already connected to,
remove that home's `.vscode-server/extensions` directory and `.vscode-server/data/Machine/settings.json`: home-manager
refuses to replace them.

In a devbox project, [`session`](#session) places them without home-manager.

VS Code itself, and the server it needs in such a home, are pinned here too: see [the VS Code version](vscode-release.md).

Every extension in these lists comes from the [vetted catalog](vscode-catalog.md), whatever nixpkgs you use.

---

## AI Modules

### ai-claude

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `enable` | bool | false | Enable Claude Code |
| `dangerouslySkipPermissions` | bool | false | Skip permission checks |
| `tokenFile` | string or null | null | File to read `CLAUDE_CODE_OAUTH_TOKEN` from when `claude` starts |

**Provides:**
- `packages.claude-wrapper`
- `ai.claude.devShell` - respects `dangerouslySkipPermissions`
- `ai.claude.devShellUnrestricted` - always skips permissions

**Skills and agents:** `ai.skills.<name>.enable` and `ai.agents.<name>.enable` choose the shared ones, and
`homeModules.ai` installs them in a home. The enabled languages set the defaults: see [skills](skills.md#installing).

**Outside a shell:** `nix-devx.lib.mkClaude { inherit pkgs; tokenFile = "…"; }` returns the same wrapper as a
package, for home-manager.

**Token:** `tokenFile` is a string, never a nix path (a path would copy the token into the store). Only
`claude` and its children see the token, and one already in the environment wins.

**Config directory:** set `CLAUDE_CONFIG_DIR` in the environment (a project's `.envrc` is the usual
place). The module does not set it — unset means Claude uses its own `~/.claude`. It also writes
nothing unless that variable is set, so entering the shell never seeds state in an unmanaged home.

**Telemetry** is disabled unconditionally: Claude reads these flags as set-or-not, so a value of `0`
would turn the behaviour ON rather than off, and there is no way to express "off" other than omitting
the variable. They are therefore not configurable.

**Version:** the default `ai.claude.package` is [pinned and checked](claude-release.md), whatever nixpkgs you use. It is
imported with unfree allowed inside the module, so a consumer needs `allowUnfree = true` only if it sets its own
`ai.claude.package` from its own `pkgs`.

---

### ai-bmad-method

BMad Method is an AI-driven agile development framework with 12+ specialized agents
(PM, Architect, Developer, UX, Scrum Master, etc.) and 34+ workflows for the complete
software development lifecycle.

- **GitHub:** https://github.com/bmad-code-org/BMAD-METHOD
- **Documentation:** https://docs.bmad-method.org
- **npm:** https://www.npmjs.com/package/bmad-method

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `enable` | bool | false | Enable BMad Method |

**Provides:** `packages.bmad-method`, `ai.bmad-method.devShell`

---

## Session

### session

For the flake of a [devbox](https://github.com/screwyprof/devbox) project. Its shell puts into the project's home what
the other modules declare, so the flake needs no home-manager and does not have to know whose home it is:

- the VS Code extensions and settings of `editors-vscode`
- the skills and agents of `ai-claude`
- the services declared below

```nix
imports = with inputs.nix-devx.flakeModules; [ session languages-rust editors-vscode ai-claude ];

perSystem = { config, pkgs, ... }: {
  languages.rust.enable = true;
  ai.claude.enable = true;

  session.services.web = {
    path = [ pkgs.my-server ];
    script = "exec my-server --port 8000";
  };

  devShells.default = pkgs.mkShell {
    inputsFrom = [
      config.session.devShell
      config.languages.rust.devShell
      config.ai.claude.devShell
    ];
  };
};
```

| Option | Type | Default | Description |
|--------|------|---------|-------------|
| `session.services.<name>` | attribute set | `{ }` | A program that runs as long as the project's cage does |

**Provides:** `session.devShell`

- **When:** only when devbox starts the shell, which it marks with the variable `DEVBOX_SESSION_START`. `nix develop` on
  the same flake changes no home.
- **What the project drops** is gone after the next start.
- **What is there already** stays, and the shell names what is in its way. So in a home VS Code has connected to before,
  first remove the `.vscode-server/extensions` directory and `.vscode-server/data/Machine/settings.json`.
- **Links from home-manager** are replaced, because a project may have used it before. So do not let a home-manager home
  place the same files, with `homeModules.editors-vscode` or `homeModules.ai`, or a service of the same name:
  its next activation would fail.
- **Services** take the options of NixOS's
  [`systemd.user.services.<name>`](https://search.nixos.org/options?channel=unstable&query=systemd.user.services): `script`,
  `path`, `environment`, `after`, `serviceConfig` and the rest. The flake only describes them, and the cage's own systemd
  runs them. Unless told otherwise, one starts with the cage, in the home directory, and again after a crash. One with
  `startAt` runs on that schedule instead. A change is used after the cage's next start.
- **systemd checks each service** when the shell is built, so a misspelled setting or a unit it would refuse is an error
  there.
- **A service does not see** the shell's packages or variables. Delivered secrets are in `/run/devbox/secrets.env`:
  source it in `script`. `EnvironmentFile` does not work, because it is a shell script.
- **A native project** has no systemd of its own, so its services do not run, and the shell says so.

The Claude extension is unfree, so `pkgs` needs `allowUnfree`.

---

## Stacking Dev Shells

Combine modules by stacking their devShells:

```nix
perSystem = { config, pkgs, ... }: {
  languages.go.enable = true;
  languages.nix.enable = true;
  ai.claude.enable = true;

  devShells.default = pkgs.mkShellNoCC {
    inputsFrom = [
      config.languages.go.devShell
      config.languages.nix.devShell
      config.ai.claude.devShell
    ];
  };
};
```
