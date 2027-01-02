# devbox session flakes

**Personal, not reusable.** These are one operator's projects, and nothing in `nix-devx` may depend on them. For a
starting point anyone can use, see [`templates/`](../docs/templates.md).

A session flake says what one project brings: its tools, its VS Code extensions and settings, its skills and agents.
It knows nothing about the operator's `nix-config`. devbox puts two things together at `up`:

- **The home** is the operator's, from the config the node points at (`devbox vm operator-flake`).
- **What the project brings** is linked into that home by the project's own shell: `config.session.devShell` in
  `devShells.default`. It does so only when devbox starts the project, so `nix develop` elsewhere changes no home.

To change something for one project, set it in its session flake. To change the home itself for one project, add
`devbox-cage@<name>` or `devbox-native@<name>` in `nix-config`.

## With a home of its own

`ci-runner` and `devbox-agentic` run services, and only a home can hold those so far. They extend the operator's home
and declare the result:

```
flake.devbox.<system>.home = (<operator home>.extendModules { modules = [ … ]; }).activationPackage;
```

devbox builds that attribute at every `up`, activates it instead of the operator's home, and for a cage plants a
node-side gcroot for it (`cage-home-<slug>`). That gcroot is why a session flake belongs in a repo rather than
in a script: **a cage cannot root its own closure**, so anything it installs by hand is collectable,
and a `nix-collect-garbage` turns it into `203/EXEC` at the next start.

`devbox.<system>.home` must **be** the derivation — `.activationPackage`, not the home-manager
configuration attrset. Handing over the attrset fails with
`'devbox.<system>.home.type' is not a string but a set`, and `up` only warns.

The `operator` revision in such a flake is only the default: when the node has its own operator ref, `up` builds with
that one.

## Where they live

They live here so that all of them are versioned in one place, and not in `nix-config` because a session flake
configures a *project's* environment, not a *machine's*.

## Using one

A project that needs nothing beyond one language installs a template as it is: run the commands below in
`devbox/templates/<language>`, with the project's name.

Otherwise start from a template, in this repo, so the project's flake is versioned here:

```
mkdir devbox/<name> && cd devbox/<name>
nix flake init -t "path:$(git rev-parse --show-toplevel)/devbox#go"    # or #nix, #rust
git add .    # nix does not see untracked files
```

Edit it to fit the project and commit it. Then, in the flake's directory, copy it into the project's `session/` tree
on the node and point the project at it. `--flake` takes an absolute path and is **persisted**, so a later bare `up`
reuses it — there is no manifest to hand-edit.

```
sudo mkdir -p /work/projects/<name>/session
sudo install -o root -g root -m 644 flake.nix flake.lock \
  /work/projects/<name>/session/
devbox down <name>
devbox up <name> --flake /work/projects/<name>/session
```

`install` rather than `cp`, because the modes are DECLARED: the tree must end up `root:root` for the
reason below, and `cp` would carry whatever the source happened to have.

The `session/` tree is `root:root` on the node and reaches the cage **read-only**, at
`/run/devbox/flake` — so the occupant can read the thing that defines its own environment and cannot
change it. That is also why this is a copy rather than a checkout: nothing in the cage can `git pull`
into a read-only bind, so updating it is a node-side act.

The two with a home share one lock and all the others another, with the same tool versions in both, and a test enforces
it. To update, run `nix flake update` in one flake of each group and copy its `flake.lock` to the rest of the group.

Every flake that enables Claude also installs the [shared skills and the reviewer agent](../docs/skills.md).
Some of the skills come only with a language. To leave one out, set for example `ai.skills.audit.enable = false;` next
to `ai.claude.enable`.

| flake | what uses it, or what it is |
|---|---|
| [`templates/go`](templates/go/) | cqrs, delegator, funky-pumkin, interactor, payment, prettycov, prettycov-review |
| [`templates/nix`](templates/nix/) | nix-devx, and nix-config once it has a session flake |
| [`templates/rust`](templates/rust/) | agent-canvas, angry-reviewer (both are clones of `devbox`) |
| [`ci-runner`](ci-runner/) | the self-hosted GitHub Actions runner for `screwyprof/devbox` |
| [`devbox`](devbox/) | devbox itself, the one native project; its own flake brings the toolchain |
| [`devbox-agentic`](devbox-agentic/) | OpenHands Agent Canvas behind Caddy, as services |
| [`happygopher`](happygopher/) | the happygopher.nl website; its own flake brings the Node toolchain |
| [`testy-eventstorming`](testy-eventstorming/) | Go and Rust, with PlantUML and Context Mapper |
| [`unison`](unison/) | a playground: Unison, Go, Haskell, OCaml, Scala |
| [`wp-legacy`](wp-legacy/) | Python, and what its packages need to build and run |
