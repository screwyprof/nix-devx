# nix-devx

Modular development environments with flake-parts.

## Quick Start

### As a Flake Input

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixpkgs-unstable";
    flake-parts.url = "github:hercules-ci/flake-parts";

    nix-devx.url = "github:screwyprof/nix-devx";
    nix-devx.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = inputs@{ flake-parts, nix-devx, ... }:
    flake-parts.lib.mkFlake { inherit inputs; } {
      imports = [ nix-devx.flakeModules.languages-go ];

      perSystem = { config, pkgs, ... }: {
        languages.go.enable = true;

        devShells.default = pkgs.mkShellNoCC {
          inputsFrom = [ config.languages.go.devShell ];
        };
      };
    };
}
```

### From a Template

```bash
nix flake init -t github:screwyprof/nix-devx#go
nix flake init -t github:screwyprof/nix-devx#rust
nix flake init -t github:screwyprof/nix-devx#claude
```

### Ad-hoc Dev Shells

Use a development shell in any project without creating a flake:

```bash
cd any-project
nix develop "github:screwyprof/nix-devx?dir=shells/go" --no-write-lock-file
```

> **Note:** Use `--no-write-lock-file` to prevent Nix from trying to write a lock file for remote flakes.

## Modules

| Module | Description |
|--------|-------------|
| `languages-go` | Go toolchain with linting |
| `languages-rust` | Rust toolchain with cargo extensions |
| `languages-nix` | Nix formatting and linting |
| `languages-haskell` | GHC, cabal and the language server |
| `languages-scala` | JDK, sbt and scala-cli |
| `languages-ocaml` | OCaml, dune, the language server and formatter |
| `ai-claude` | Claude Code integration |
| `ai-bmad-method` | BMad Method framework |
| `session` | A devbox project's extensions, settings, skills and processes, put in place by its own shell |

For home-manager: `homeModules.editors-vscode` places VS Code extensions and settings in a home opened through
Remote-SSH ([details](docs/modules.md#editors-vscode)), and `homeModules.ai` installs shared skills and agents for
Claude Code ([details](docs/skills.md#installing)).

## Documentation

- **[Modules Reference](docs/modules.md)** - All modules and options
- **[VS Code catalog](docs/vscode-catalog.md)** - The vetted extensions, and how to add or update one
- **[VS Code version](docs/vscode-release.md)** - The pinned app and its server, and how to check and move them
- **[Claude Code version](docs/claude-release.md)** - The pinned version, and how to check and move it
- **[Agent skills and agents](docs/skills.md)** - Shared by coding agents: reviews, audits, and help with structure and docs
- **[Templates](docs/templates.md)** - Available templates
- **[Dev Shells](docs/shells.md)** - Ad-hoc dev environments

## Developing nix-devx

To work on nix-devx itself:

```bash
nix develop
```

This project uses the [partitions pattern](https://flake.parts/partitions) from flake-parts to separate development dependencies from the hub. The `dev/` directory contains extra inputs (git-hooks, mcp-servers-nix) that are only loaded when devShells or checks are accessed.

### Dependency direction

`nix-config` (a machine's configuration) may import `nix-devx`, never the other way round. Only the
session flakes under `devbox/` may import both, because nothing imports them. The `no-nix-config` git
hook enforces this on commit and in `nix flake check`, in every `*.nix` and `flake.lock` git does not
ignore. The public `templates/` have no lock, so only their direct inputs are checked.

## Philosophy

**Versatile by design.** Pick your setup at every level:

- **direnv or nix develop?** Your choice
- **Which modules?** Mix and match any combination
- **How to stack?** Combine devShells via `inputsFrom`

direnv can be customized per-user via `.envrc` (not committed).

### Architecture

This project follows the **[flake-parts](https://github.com/hercules-ci/flake-parts)** + **[nix-dendritic](https://github.com/blake-perrott/nix-dendritic)** pattern:

- **flake-parts** provides composable flake modules with per-system configuration
- **nix-dendritic** pattern emphasizes modular, importable flake outputs

Each module is self-contained and can be imported independently, making it easy to mix and match language tooling, AI integrations, and development workflows.
