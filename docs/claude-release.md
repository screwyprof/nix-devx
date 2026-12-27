# The Claude Code version

`ai.claude` and `lib.mkClaude` give you the `claude` in `nix-devx`'s `nixpkgs-claude` input, pinned to a commit. In this
repo `nix flake update` does not move it. In yours it moves `nix-devx`, and `claude` with it, to what is pinned here by
then. Claude cannot update itself: `claude update` is off too.

Do not point `nixpkgs-claude` elsewhere with `follows` or an override: nothing here has checked what you would get.

A bad release can still reach us in two ways, and each has its own guard:

- **Someone other than Anthropic changes the program**, on the way or in nixpkgs. Anthropic signs the checksums of every
  release. `dev/claude-release.sh` checks that signature against the checksums we pinned, and Nix checks the program
  against the checksums. The signature does not cover the rest of nixpkgs: the wrapper, and tools such as ripgrep.
- **Anthropic itself ships a bad release.** Nobody can review a closed program of this size, so the guard is to wait:
  use releases that are at least 14 days old, when others have had time to notice. Go younger only for something you
  need, such as a new model, and say what next to the pin in `flake.nix`.

Neither makes `claude` safe to trust with everything: run it in a sandbox.

The VS Code extension brings its own `claude`, which the [catalog](vscode-catalog.md) covers, except in this repo's own
dev container, which installs the newest extension.

## Checking and updating

```
nix develop -c dev/claude-release.sh
```

It fails if Anthropic did not sign the pinned checksums. It also prints how old the pinned release is.

To move to another release:

1. Find the nixpkgs commit that brought it, and copy its full hash:
   <https://github.com/NixOS/nixpkgs/commits/master/pkgs/by-name/cl/claude-code>
2. Read what changed there since our commit. Normally only `manifest.zst.json` does. A change in `package.nix` can run
   code of its own, and the signature does not cover it. The commit also brings its own versions of everything else
   the package uses.
3. Put the commit in `flake.nix`'s `nixpkgs-claude` and run `nix flake lock`. Then run `nix flake update nix-devx` in
   every directory under `shells/`, which have locks of their own.
4. Save the signature for the tests, replacing the old release's directory:
   `dev/tests/fixtures/claude-release/claude-code-releases/<version>/manifest.zst.json.sig`, from
   `https://downloads.claude.ai/claude-code-releases/<version>/manifest.zst.json.sig`.
5. In `nix develop`, run `dev/claude-release.sh` and `bats dev/tests/claude.bats dev/tests/claude-release.bats`.
6. The flakes in `devbox/` lock a published `nix-devx`, so they follow after the merge: run
   `nix flake update nix-devx` in one of them and copy its `flake.lock` to the others.
