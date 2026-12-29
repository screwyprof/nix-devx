# Agent skills

Shared skills for coding agents, in the [Agent Skills](https://agentskills.io/specification) format: a directory per
skill under [`skills/`](../skills/), with a `SKILL.md`. They are plain files, so they work without Nix too.

| Skill | What it does |
|---|---|
| [`rust-review`](../skills/rust-review/SKILL.md) | Reviews Rust against Microsoft's Pragmatic Rust Guidelines |
| [`nix-review`](../skills/nix-review/SKILL.md) | Reviews flakes, modules and packages for real defects |

Two header fields, `context: fork` and `agent`, are not in that format. They are
[Claude Code's](https://code.claude.com/docs/en/skills#run-skills-in-a-subagent): the review runs in a subagent, so the
guidelines do not fill your conversation. They only work at the top level, not under `metadata`. The format's strict
validator (`skills-ref`) and uploads to claude.ai reject them, so remove those two lines there.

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
alone. Leave project names and paths out. Set `license`. For text taken from elsewhere, check that its licence allows it, and keep the
notice. Then run `bats dev/tests/skills.bats`.
