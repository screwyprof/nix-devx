# The Claude Code version

Everyone who uses `ai.claude` or `lib.mkClaude` gets the same `claude`: the one in `nix-devx`'s `nixpkgs-claude` input,
pinned to a commit. `nix flake update` does not move it. Claude's own updater is off.

A bad release can still reach us in two ways, and each has its own guard:

- **Someone other than Anthropic changes the program**, on the way or in nixpkgs. Anthropic signs the checksums of every
  release. `dev/claude-release.sh` checks that signature against the checksums we pinned, and Nix checks the program
  against the checksums.
- **Anthropic itself ships a bad release.** Nobody can review a closed program of this size, so the guard is to wait:
  use releases that are at least 14 days old, when others have had time to notice. Go younger only for something you
  need, such as a new model.

Neither makes `claude` safe to trust with everything: run it in a sandbox.

The VS Code extension brings its own `claude`, which the [catalog](vscode-catalog.md) covers.

## Checking and updating

```
dev/claude-release.sh
```

It fails if Anthropic did not sign the pinned checksums. It also prints how old the pinned release is.

To move to another release:

1. Find the nixpkgs commit that brought it, and copy its full hash:
   <https://github.com/NixOS/nixpkgs/commits/master/pkgs/by-name/cl/claude-code>
2. Read what changed there since our commit. Normally only `manifest.zst.json` does. A change in `package.nix` can run
   code of its own, and the signature does not cover it.
3. Put the commit in `flake.nix`'s `nixpkgs-claude` and run `nix flake lock`. Then run `nix flake update nix-devx` in
   every directory under `shells/`, which have locks of their own.
4. Run `dev/claude-release.sh` and `bats dev/tests/claude.bats dev/tests/claude-release.bats`.
