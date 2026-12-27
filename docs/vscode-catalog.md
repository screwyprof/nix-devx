# The vetted VS Code catalog

A VS Code extension runs with your permissions, and a hijacked publisher account reaches everyone at the next update.
So `nix-devx` installs only what [`vscode-catalog.json`](../modules/editors/vscode-catalog.json) lists, at the version
it lists. Being on the list means a person reviewed the pull request that put it there.

- **Fixed versions.** Extensions come from `nix-devx`'s own `nixpkgs-vscode` input, pinned to a commit, or from the
  marketplace by hash. Your nixpkgs and overlays do not change them.
- **Refused otherwise.** `nix-devx`'s own lists cannot name an extension outside the catalog, and a version other than
  the vetted one does not build.

What it does not stop:

- `lib.vscodeServerExtensions` and `lib.vscodeServerHomeModule` package whatever list you pass them. Take the
  extensions from the catalog.
- Pointing `nix-devx`'s `nixpkgs-vscode` input elsewhere, with `follows` or an override. The version is still checked,
  the content is not. Leave that input alone.
- Installing one by hand where the extensions directory is writable.

## An entry

| Field | Meaning |
|---|---|
| `version` | the one version that builds |
| `released` | when the marketplace got it |
| `publisherDomain` | the domain the marketplace verified for the publisher, or null |
| `downloadsCode` | can it, as packaged, fetch and run code no hash covers: `no` (none found), `asks` first, `yes` |
| `note` | what else it runs or contacts |
| `early` | `why` a release younger than 14 days is accepted, and for which `version` (`*`: every one) |
| `hash`, or `platforms` | the marketplace file; without either it comes from `nixpkgs-vscode` |

nixpkgs builds a few from source instead of the marketplace file, `vadimcn.vscode-lldb` for one. For those the
marketplace facts describe the same version, not the same file.

## Using it

`editors.vscode` and `lib.vscodeExtensionsFor` already do. For an extension in none of their lists:

```nix
(inputs.nix-devx.lib.vscodeCatalog pkgs)."dracula-theme.theme-dracula"
```

## Checking and updating

```
dev/vscode-catalog.sh
```

It asks the marketplace about every entry. It fails on a **problem**: a version or extension that was withdrawn, a
publisher whose verified domain changed, a platform without a build, a pre-release, a wrong date, or a release younger
than 14 days. It also lists newer stable
releases that are at least 14 days old. Hijacked releases are usually found within days, so waiting avoids most of them.

To update or add an entry:

1. Look at what changed: the release notes, the source, and how releases are spaced. Several releases at once after
   years of silence is a warning sign.
2. Change `version`, `released` and, for a marketplace entry, `hash`. For the others, move the commit in `flake.nix`'s
   `nixpkgs-vscode` and run `nix flake lock`. That moves all of them, so evaluation names one that no longer matches.
3. Set `downloadsCode` and `note` again from the new version's code.
4. Run the script and `bats dev/tests/vscode-catalog.bats`.
