# Agent skills and agents

Shared skills for coding agents, in the [Agent Skills](https://agentskills.io/specification) format: a directory per
skill under [`skills/`](../skills/), with a `SKILL.md`. They are plain files, so they work without Nix too.

| Skill | What it does |
|---|---|
| [`rust-review`](../skills/rust-review/SKILL.md) | Reviews Rust against Microsoft's Pragmatic Rust Guidelines |
| [`nix-review`](../skills/nix-review/SKILL.md) | Reviews flakes, modules and packages for real defects |
| [`audit`](../skills/audit/SKILL.md) | Audits a codebase, or what landed since the last audit; tracks findings |

`argument-hint`, `context: fork` and `agent` are not in that format but
[Claude Code's](https://code.claude.com/docs/en/skills#run-skills-in-a-subagent). The last two run the review in a
subagent, so the guidelines do not fill your conversation; `argument-hint` only shows what to type after the skill's
name. They only work at the top level, not under `metadata`. The format's strict validator (`skills-ref`) and uploads to
claude.ai reject them, so remove those lines there.

## Using one

In a home-manager configuration, one line per skill:

```nix
home.file.".claude/skills/rust-review".source = "${inputs.nix-devx}/skills/rust-review";
```

Without Nix, copy the skill's directory into `~/.claude/skills`, or into a project's `.claude/skills`.

In Claude Code a skill in the home **replaces** a project's skill with the same name. Keep what is particular to a
project in its `CLAUDE.md`, which these skills read, and delete the project's old copy.

## Adding one

Name the directory as the `name` in its header, and say in `description` when to use it: an agent chooses by that line
alone. Leave project names and paths out. Set `license`. For text taken from elsewhere, check that its licence allows
it, and keep the notice. Then run `bats dev/tests/skills.bats dev/tests/agents.bats`.

## The reviewer agent

[`agents/reviewer.md`](../agents/reviewer.md) is an adversarial reviewer in Claude Code's
[agent format](https://code.claude.com/docs/en/sub-agents). It reviews a change, a plan or a design, ends on a verdict
and never edits the project. Run a whole session as the reviewer, best in a checkout of its own:

```bash
claude --agent reviewer
```

To make that the default there, put `{ "agent": "reviewer" }` in `.claude/settings.local.json`. The agent's text then
replaces Claude Code's own system prompt; the project's `CLAUDE.md` still loads. For the big, occasional review, ask it
to run `/audit`.

Install it as one file:

```nix
home.file.".claude/agents/reviewer.md".source = "${inputs.nix-devx}/agents/reviewer.md";
```

An agent works the other way round from a skill: a project's own `.claude/agents/reviewer.md` **wins** over the one in
the home. Delete the project's copy to get the shared one.

### What belongs where

| File | What it holds | Who changes it |
|---|---|---|
| `agents/reviewer.md`, here | how to review, on any project | a pull request here |
| `.claude/reviewer-project.md`, in the project | threat model, design rules, machine limits | the project |
| `.claude/reviewer-lessons.md`, in the project | dated notes on findings that were waived or corrected | the operator |
| `~/.claude/agent-memory/reviewer/` | the reviewer's notes and audit ledger, one file each per project | the reviewer |

Both project files are optional. The reviewer reads them from the base, so a change cannot excuse itself in them. A
useful `reviewer-project.md` answers: who could attack this and what do they control, what is already accepted, what is a
change compared with, which gates can run here, and what must never be touched.

A lesson starts in the project. When it would have helped on another project too, it moves here, and the project's entry
goes. Name the review that taught it in the pull request. Prefer sharpening a line to adding one.
