# The VS Code version

`lib.vscode` gives you the VS Code app, and `lib.vscodeServerFiles` the server it needs in every home it opens over
Remote-SSH. Both are pinned by [`vscode-releases.json`](../modules/editors/vscode-releases.json). In this repo
`nix flake update` does not move them. In yours it moves `nix-devx`, and VS Code with it.

VS Code only talks to a server of its own commit. If a home does not have that one, Remote-SSH downloads about 635 MB
into it. So take the app and the server from the same `nix-devx`:

```nix
programs.vscode.package = inputs.nix-devx.lib.vscode pkgs; # where you sit
home.file = inputs.nix-devx.lib.vscodeServerFiles pkgs; # in each home you connect to, Linux only
```

The app needs `allowUnfree`. The server has the same license, but Nix does not ask for it. Its programs are not patched, so NixOS needs `programs.nix-ld.enable`.

The app comes from the same `nixpkgs-vscode` commit as the [extensions](vscode-catalog.md), so they are vetted together.
Do not point that input elsewhere with `follows` or an override.

What guards against a bad release:

- **Someone other than Microsoft changes it.** `dev/vscode-release.sh` compares our hashes with the checksums Microsoft
  publishes, and our commit with the release's tag on GitHub. Nix checks the files against our hashes. The checksums come
  from the same service as the files, so this does not help if that service itself is taken over.
- **Microsoft ships a bad release.** We wait until a release is at least 14 days old. A security fix can go sooner: say
  why in the release's `early` field.

An app in the Nix store cannot replace itself, so security fixes wait for us. Look for a new version at least once a
month.

## Checking and updating

```
nix develop -c dev/vscode-release.sh
```

It fails on a **problem**: a hash, commit or date that differs from what is published, or a release younger than 14 days
without a reason. It also says when a newer release is out.

Run it for every change to a pin. The tests use made-up answers from Microsoft, so only this run checks the real ones.

To move to another release:

1. Read the [release notes](https://code.visualstudio.com/updates) and the
   [security advisories](https://github.com/microsoft/vscode/security/advisories).
2. Find a nixpkgs commit that has it, and read what changed in its VS Code package since ours:
   <https://github.com/NixOS/nixpkgs/commits/master/pkgs/applications/editors/vscode>
3. Put the commit in `flake.nix`'s `nixpkgs-vscode` and run `nix flake lock`. This also moves the extensions that come
   from nixpkgs: evaluation names each one that no longer matches the [catalog](vscode-catalog.md#checking-and-updating).
   Vet those too.
4. In `nix develop`, run `dev/vscode-release.sh --pin`. It adds the release and keeps the one before it.
   To pin again before the pull request is merged, first restore `modules/editors/vscode-releases.json` from `main`.
   Otherwise the release people still run is dropped.
5. Run `nix flake update nix-devx` in every directory under `shells/`, which have locks of their own.
6. Run `dev/vscode-release.sh`, then `bats` on `vscode-release.bats`, `vscode-catalog.bats` and `claude-release.bats` in
   `dev/tests/`. The last one fails on a shell that was left behind.

When you install the update, do the remote homes first and the app last. The homes then have both servers, so neither
the old app nor the new one has to download anything. That holds for one release at a time: coming from an older one, go
through the `nix-devx` commits in between.
