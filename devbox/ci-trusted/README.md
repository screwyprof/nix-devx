# ci-trusted — the runner for jobs that hold a secret

A second declared runner, built from the same module as [`ci-runner`](../ci-runner/README.md) with a
different name and the single label `trusted`. Why it exists, and what does and does not keep PR code off
it, is in this directory's `flake.nix`.

Setup is `ci-runner`'s, with the project name changed: point the project at this flake, put
`.local/share/github-runner` in its `persist` set, give it the `executor` profile, then register it once
with a minted token exactly as `ci-runner`'s README describes, substituting `ci-trusted` for `ci-runner`.
