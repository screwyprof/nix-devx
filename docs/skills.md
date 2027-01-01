# Agent skills and agents

Shared skills for coding agents, in the [Agent Skills](https://agentskills.io/specification) format: a directory per
skill under [`modules/ai/skills/`](../modules/ai/skills/), with a `SKILL.md`. They are plain files, so they work without
Nix too.

| Skill | What it does | On by default with |
|---|---|---|
| `rust-review` | Reviews Rust against Microsoft's Pragmatic Rust Guidelines | `languages.rust` |
| `nix-review` | Reviews flakes, modules and packages for real defects | `languages.nix` |
| `audit` | Audits a codebase, or what landed since the last audit; tracks findings | every project |
| `glazkov` | Finds why a document, CLI, API or config does not hang together, and what to cut | every project |
| `writing-docs` | Decides what goes into a document, what stays out and where it belongs | every project |

## Installing

With Nix this takes two steps: a project's flake chooses, and something installs: the [`session`](modules.md#session)
shell in a devbox project, or a home. Without Nix, copy the files.

**A flake** chooses with the `ai-claude` module. Every skill has an option `ai.skills.<name>.enable`, and every agent
`ai.agents.<name>.enable`. `ai.claude.enable` turns on what the table above says and the `reviewer` agent. Name one only
to change that:

```nix
ai.claude.enable = true;
languages.rust.enable = true;

ai.skills.nix-review.enable = true;
ai.skills.audit.enable = false;
```

**A home** installs with `homeModules.ai`, a home-manager module that puts them under `~/.claude`. Everything is off
there until something turns it on. To take what the flake chose, where `config` is `perSystem`'s:

```nix
imports = [ inputs.nix-devx.homeModules.ai ];
ai = { inherit (config.ai) skills agents; };
```

Or choose by hand, with no flake module at all:

```nix
imports = [ inputs.nix-devx.homeModules.ai ];
ai.skills.audit.enable = true;
```

When several modules set the options, the home gets what any of them turns on. To drop one that another module turns on,
use `lib.mkForce false`.

When a home imports this module from two versions of this flake, the first one wins, with its list of skills. If that is
the older one, a project that passes on its choice fails on a newer skill: `The option … does not exist`, even with that
skill off. So import the module either in the operator's home or in the projects, or keep both on one version.

**By hand**, copy a skill's directory into `~/.claude/skills` and an agent's file into `~/.claude/agents`, or into the
same places under a project's `.claude`. claude.ai refuses header fields that are Claude Code's own: remove
`argument-hint`, `context` and `agent` before you upload a skill there.

In Claude Code a skill in the home **replaces** a project's skill with the same name, so delete the project's old copy.
Keep what is particular to the project in its `CLAUDE.md`. `audit` and the reviewer have
[files of their own](#what-belongs-where).

## Running one

Ask for what you need, and the agent picks the skill by its description. Or name it: `/rust-review`,
`/glazkov docs/skills.md`. `rust-review` and `nix-review` work in a subagent, so the guidelines do not fill your
conversation.

## The reviewer agent

[`reviewer.md`](../modules/ai/agents/reviewer.md) is an adversarial reviewer in Claude Code's
[agent format](https://code.claude.com/docs/en/sub-agents). It reviews a change, a plan or a design, ends on a verdict
and never edits the project. Run a whole session as the reviewer, best in a checkout of its own:

```bash
claude --agent reviewer
```

To make that the default there, put `{ "agent": "reviewer" }` in `.claude/settings.local.json`. The agent's text then
replaces Claude Code's own system prompt; the project's `CLAUDE.md` still loads. For the big, occasional review, ask it
to run `/audit`.

An agent works the other way round from a skill: a project's own `.claude/agents/reviewer.md` **wins** over the one in
the home. Delete the project's copy to get the shared one.

### What belongs where

| File | What it holds | Who changes it |
|---|---|---|
| `modules/ai/agents/reviewer.md`, here | how to review, on any project | a pull request here |
| `.claude/reviewer-project.md`, in the project | threat model, design rules, machine limits | the project |
| `.claude/reviewer-lessons.md`, in the project | dated notes on findings that were waived or corrected | the operator |
| `~/.claude/agent-memory/reviewer/` | the reviewer's notes and audit ledger, one file each per project | the reviewer |

Both project files are optional. The reviewer reads them from the base, so a change cannot excuse itself in them. A
useful `reviewer-project.md` answers: who could attack this and what do they control, what is already accepted, what is
a change compared with, which gates can run here, and what must never be touched.

A lesson starts in the project. When it would have helped on another project too, it moves here, and the project's entry
goes. Name the review that taught it in the pull request. Prefer sharpening a line to adding one.

## Adding one

Name the directory as the `name` in its header, and say in `description` when to use it: an agent chooses by that line
alone. Leave project names and paths out. Set `license`. For text taken from elsewhere, check that its licence allows
it, and keep the notice.

The options follow from the files. A new skill is on for every project with `ai.claude.enable`, unless you tie it to a
language in `languageOf`, in [`_claude.nix`](../modules/ai/_claude.nix). Add it to the table at the top, and to the
lists of default skills in `dev/tests/ai-shared.bats`. Then run `make test`.

`argument-hint`, `context: fork` and `agent` are not in the Agent Skills format but
[Claude Code's](https://code.claude.com/docs/en/skills#run-skills-in-a-subagent). The last two run the skill in a
subagent; `argument-hint` shows what to type after its name. They only work at the top level, not under `metadata`. The
format's strict validator, `skills-ref`, rejects them.
