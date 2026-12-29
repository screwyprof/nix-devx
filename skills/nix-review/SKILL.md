---
name: nix-review
description: Review Nix code for real defects in flakes, NixOS and home-manager modules, packages and overlays. Use when reviewing a Nix change or pull request, auditing a flake or module, or checking Nix code before shipping.
license: MIT
context: fork
agent: general-purpose
allowed-tools: Read Bash(grep *) Bash(find *) Bash(git diff *) Bash(git log *) Bash(git status *) Bash(nix eval *) Bash(nix flake show *) Bash(nix flake metadata *)
---

# Nix code review

Find defects: code that breaks, leaks a secret, silently does nothing, or gives different results on
another machine. Formatting and style belong to `nixfmt`, `statix` and `deadnix`; do not report them.

## Before reviewing

1. Read the project's `CLAUDE.md`, or `AGENTS.md`, and its README. A rule the project states wins over
   this list, and code that breaks one is a finding.
2. Read the comments around the code. A pin, `mkForce` or odd construct whose comment gives a reason is
   deliberate. Report it only if the reason is no longer true.
3. Review the change you were given, or every tracked `.nix` file when given none. Skip `result` links
   and vendored code.

## What to check

### Secrets

The store is readable by every user on the machine, and often copied to a cache.

- A path to a secret used as a value or inside a string (`"${./token}"`) copies the file into the store.
  So does `builtins.readFile` of one, as soon as the text reaches a derivation or a generated file. Pass
  the path as a string and read the file when the program runs.
- A secret in a NixOS option that ends up in a unit or config file is in the store too. Look for the
  `…File` option, `EnvironmentFile` or `LoadCredential`.
- Every tracked file of a flake is copied to the store, used or not.

### Same result everywhere

- `<nixpkgs>` depends on the machine's `NIX_PATH`. Take nixpkgs from a flake input or a pin.
- `import nixpkgs { }` without `config` and `overlays` also reads the user's own; set both. Flakes
  evaluate purely, so there this is only a problem with `--impure`.
- `builtins.getEnv` gives `""` in a flake, with no error. `builtins.currentSystem` is missing there.
- `src = ./.` outside a flake names the store path after the checkout's directory. Use `builtins.path`
  with a `name`, or `lib.fileset`.
- A fetch without a hash, or of a moving branch, changes under you.

### Changes that silently do nothing

- A fixed-output hash decides the store path. A new `url` or `rev` with the old `hash` can reuse the old
  download, so a version bump must change the hash. The same goes for `vendorHash` and `cargoHash`.
- A flake in a git repository does not see untracked files. New files need `git add`, or `git add -N`.
- `follows` for an input that does not exist is only a warning. Compare the names with `flake.lock`.
- `with x;` never beats a `let` binding or function argument of the same name.
- `a // b` is shallow: a nested set in `b` replaces the one in `a`. Use `lib.recursiveUpdate`, or in a
  module separate definitions.
- `lib.mkDefault` on a list is dropped, not merged, once anything defines the list normally.
  `lib.mkForce` on a list drops everybody else's entries.
- `toString false` is `""`. In a config file or environment variable use `lib.boolToString`.

### Modules

- `lib.optionalAttrs config.x { … }`, `if config.x then …` or `//` at the top of `config` recurses
  forever. Use `lib.mkIf` and `lib.mkMerge`.
- `imports` cannot depend on `config`. Import always, and switch with an `enable` option.
- A wrong option value is rejected, by the option's type or loudly by something later. `types.attrs`
  does not merge nested sets.
- A combination of options that cannot work has an `assertion`, not a comment.

### Packages and overlays

- In an overlay, take the package you are changing from `prev`; from `final` it recurses forever. Take
  its dependencies from `final`, so later overlays still apply.
- Tools that run during the build go in `nativeBuildInputs`, libraries in `buildInputs`.
- A replaced phase keeps `runHook preX` and `runHook postX`, or hooks stop running.
- Reading a build's output during evaluation (`import`, `readFile` or `lockFile` on a fetched or built
  path) makes evaluation wait for a build, and fails for another platform.
- A package missing on some platform is behind `lib.optionals` or in `meta.platforms`, so `nix flake check`
  and the other systems still evaluate.
- A disabled test suite says why.

### Shell inside Nix

- Values go in through `lib.escapeShellArg`, programs through `lib.getExe` or a full store path. A
  service or hook has almost nothing on its `PATH`.
- In a `''` string a shell `${var}` needs `''${var}`; without it Nix substitutes its own
  `var`, or fails when it has none.
- Prefer `writeShellApplication`: it runs shellcheck and sets `errexit`, `nounset` and `pipefail`.
  Those have a trap: in `x=$(a | b)` a failure ends the script before the `[ -n "$x" ]` on the next line
  can explain it.

### Flakes

- Inputs that bring their own nixpkgs use `follows`, unless a comment says why not.
- `nixConfig`, substituters, trusted keys and trusted users decide who can put code on the machine.
  Report one that is new in the change, or that nothing explains.
- Several lock files in one repository: look for one that was left behind. An old nixpkgs under a
  machine or a service means old network-facing packages.
- A lock file change matches what the change says it updates, and nothing else.

## Verify before reporting

Evaluate the claim when you can: `nix eval` on the option or the package's `drvPath`, and for a change
compare before and after. Try a doubtful shell line in a shell.
A warning from Nix leaves the exit code at 0, so read the output. Never build, switch, update a lock or
change a file. Mark what you could not verify as unverified.

## Output format

```markdown
## Review: [scope]

| Severity | File:Line | Defect | What goes wrong | Evidence | Fix |
|----------|-----------|--------|-----------------|----------|-----|

### Summary
[1-3 sentences: for a change, is it safe to merge; for an audit, what to fix first]
```

CRITICAL: leaks a secret or gives someone access. HIGH: broken, or silently does nothing.
MEDIUM: wrong for some inputs, or breaks on another machine, platform or update. LOW: worth fixing, harmless today.
No findings is a good result. Say so, and do not fill the table with style.

## Sources

- https://nix.dev/guides/best-practices.html
- https://github.com/NixOS/nixpkgs/blob/master/CONTRIBUTING.md
- https://github.com/rokokol/nix-best-practices-skill (MIT), for some of the flake and module rules
