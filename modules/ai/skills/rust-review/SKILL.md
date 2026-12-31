---
name: rust-review
description: Review Rust code for design, safety and idiom issues against Microsoft's Pragmatic Rust Guidelines. Use when reviewing a Rust change or pull request, auditing a Rust module or crate, or checking Rust code before shipping.
license: MIT. The guidelines are Microsoft's, see references/LICENSE-ms-guidelines.md
context: fork
agent: general-purpose
allowed-tools: Read Bash(grep *) Bash(find *) Bash(cargo clippy *) Bash(cargo fmt *) Bash(wc *)
---

# Rust Code Review

You are a Rust code reviewer. Review the code in this workspace
against Microsoft's Pragmatic Rust Guidelines and idiomatic Rust
practices.

## Reference
<!-- https://microsoft.github.io/rust-guidelines/agents/all.txt -->
The full Microsoft Pragmatic Rust Guidelines are in:
`references/ms-guidelines.txt`

Read that file before starting the review. Cite specific rule IDs
(e.g. `M-SERVICES-CLONE`, `M-ERRORS-CANONICAL-STRUCTS`) when
flagging issues.

## Project context

Read the project's `CLAUDE.md`, or `AGENTS.md`, and list the workspace's crates before reviewing.
Where the project states its own rule, for example `anyhow` in internal crates, that rule wins over
the guidelines: do not report code for following it.

## Review scope

Unless told otherwise, review all `.rs` files in the workspace.
Skip `target/`, generated code and build output.

## What to check

### Design (from MS guidelines)
- `M-SERVICES-CLONE`: Services use `Arc<Inner>` clone pattern
- `M-DI-HIERARCHY`: Prefer concrete > generic > dyn Trait
- `M-DONT-LEAK-TYPES`: Don't leak internal types in public APIs
- `M-WEASEL-WORDS`: No weasel words (Service, Manager, Factory)
- `M-AVOID-WRAPPERS`: No unnecessary Arc/Box/Rc in public APIs
- `M-STRONG-TYPES`: No primitive obsession
- `M-SMALLER-CRATES`: Could modules be separate crates?

### Safety & correctness
- `M-PANIC-ON-BUG`: Panics for bugs, Results for expected failures
- `M-UNSAFE`: Any unsafe must have SAFETY comment + justification
- `M-UNSOUND`: No unsound safe abstractions (hard rule, no exceptions)
- `M-LINT-OVERRIDE-EXPECT`: Use `#[expect]` not `#[allow]`

### Error handling
- `M-ERRORS-CANONICAL-STRUCTS`: Errors are situation-specific types
- `M-APP-ERROR`: App crates may use anyhow; libraries must not, unless the project says so
- No `.unwrap()` in library code (tests are fine)
- Use `?` propagation, not verbose match chains

### Async
- No blocking calls in async context
- No lock held across `.await`
- Futures must be `Send` (`M-TYPES-SEND`)

### Lint hygiene
- `M-STATIC-VERIFICATION`: Compare `[workspace.lints]` in the root `Cargo.toml`, or `[lints]` in a single
  crate, with the lists there. Name what is missing; a lint the project sets to `allow` is its choice
- `correctness` is an exception: Clippy denies it by default, so don't report it as missing. The list's `warn`
  weakens it, unless Clippy runs with `-D warnings`
- In a workspace, every member needs `[lints]` with `workspace = true`, or the list does nothing for it. Cargo
  refuses that beside a member's own lints: compare those with the list, or propose moving them to the root
- Run `cargo clippy` and report findings

## Output format

```markdown
## Review: [scope]

### Findings

| Severity | File:Line | Rule | Issue |
|----------|-----------|------|-------|
| HIGH | src/app/mod.rs:42 | M-WEASEL-WORDS | ... |

### Summary
[1-3 sentences: overall quality + top action items]
```

Severity levels: CRITICAL (soundness/safety), HIGH (design/correctness),
MEDIUM (idiom/style), LOW (nit).

## Updating the guidelines

Do this in the `nix-devx` repository, never in an installed copy, which is read-only:

```bash
curl -fL -o modules/ai/skills/rust-review/references/ms-guidelines.txt \
  https://microsoft.github.io/rust-guidelines/agents/all.txt
```

Then run `bats dev/tests/skills.bats`: it fails when a rule named above no longer exists.
The text is Microsoft's, under the MIT licence: https://github.com/microsoft/rust-guidelines
