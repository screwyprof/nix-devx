# Agent skills and agents

Shared skills for coding agents, in the [Agent Skills](https://agentskills.io/specification) format: a directory per
skill under [`modules/ai/skills/`](../modules/ai/skills/), with a `SKILL.md`. They are plain files, so they work without
Nix too.

| Skill | What it does | On by default with |
|---|---|---|
| `rust-review` | Reviews Rust against Microsoft's Pragmatic Rust Guidelines | `languages.rust` |
| `nix-review` | Reviews flakes, modules and packages for real defects | `languages.nix` |
| `audit` | Audits a codebase, or what landed since the last audit; tracks findings | every project |

`argument-hint`, `context: fork` and `agent` are not in that format but
[Claude Code's](https://code.claude.com/docs/en/skills#run-skills-in-a-subagent). The last two run the review in a
subagent, so the guidelines do not fill your conversation; `argument-hint` only shows what to type after the skill's
name. They only work at the top level, not under `metadata`. The format's strict validator (`skills-ref`) and uploads to
claude.ai reject them, so remove those lines there.

## Using one

Every skill has an option `ai.skills.<name>.enable`, and every agent `ai.agents.<name>.enable`. There are two places to
set them.

**In a flake** with the `ai-claude` module, `ai.claude.enable` turns on what the table above says and the `reviewer`
agent. Name one only to change that:

```nix
ai.claude.enable = true;
languages.rust.enable = true;

ai.skills.nix-review.enable = true;
ai.skills.audit.enable = false;
```

That is only a choice. A home has to take it.

**In a home**, `homeModules.ai` is the home-manager module that puts them under `~/.claude`. Everything is off there
until something turns it on. Several modules can set the options, and the home gets what any of them turns on:

```nix
imports = [ inputs.nix-devx.homeModules.ai ];

ai = { inherit (config.ai) skills agents; };   # what the flake chose; `config` is perSystem's
ai.skills.audit.enable = true;                 # or by hand, with no flake module at all
```

When a home imports this module from two versions of this flake, the first one wins, with its list of skills. If that is
the older one, a project that passes on its choice fails on a newer skill: `The option … does not exist`, even with that
skill off. So import the module either in the operator's home or in the projects, or keep both on one version.

Without Nix, copy the skill's directory into `~/.claude/skills`, or into a project's `.claude/skills`.

In Claude Code a skill in the home **replaces** a project's skill with the same name. Keep what is particular to a
project in its `CLAUDE.md`, which these skills read, and delete the project's old copy.

## Adding one

Name the directory as the `name` in its header, and say in `description` when to use it: an agent chooses by that line
alone. Leave project names and paths out. Set `license`. For text taken from elsewhere, check that its licence allows
it, and keep the notice. The options follow from the files. If a language should bring the skill, add it to `languageOf`
in [`_claude.nix`](../modules/ai/_claude.nix) and to the table above. Then run `make test`.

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

Install it like a skill, with `ai.agents.reviewer.enable`.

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
