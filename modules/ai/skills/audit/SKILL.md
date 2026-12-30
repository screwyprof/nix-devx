---
name: audit
description: Audit a whole codebase, or everything that landed since the last audit, and give every earlier finding a status. Use when asked to audit or fully review a project, to check what landed, or to re-check old findings. Not for a single change, which is an ordinary review.
license: MIT
argument-hint: "[full | since last | an area]"
---

# Audit

A review sees one change against the bar of that change. An audit sees what only shows across many. It reports; it does
not decide what gets merged, and it changes nothing in the project.

If the `reviewer` agent is installed and you are not it, follow its rules on evidence and on leaving the project
unchanged. Either way, first read `.claude/reviewer-project.md` and `.claude/reviewer-lessons.md`, if the project has
them: its threat model, its limits, and what was waived.

## 1. Pick up where the last audit stopped

1. Find this project's ledger: `~/.claude/agent-memory/reviewer/audit-<owner>-<repository>.md`, whether or not you are
   the reviewer. Without a remote, use the directory's name. It holds the repository, the revision the last audit
   covered, and every finding with its ID and status. No such file means this is the first audit. A ledger of another
   repository is not yours: don't take findings from it, and leave it alone.
2. Fetch, and move your own checkout to the current main branch. Write down the revision you audit.
3. Read the docs again, and the commit history since the last revision: what changed and why.
4. Read the issues closed since then, and why, and the open or parked ones, and why. With the recorded decisions they
   are the list of settled points. Don't file those again. Evidence that a settled claim is false in the code is a
   finding.

## 2. Choose the scope

- **Since last time** is the default: check every open finding, and review what landed.
- **Full** when asked, on the first audit, or after a large change of structure. Full rounds over the same code stop
  paying off: they return small, old points that earlier rounds passed over. If most findings are of that kind, say so,
  and advise going back to reviewing what lands.

Say how many agents a full audit will use before starting one.

## 3. Give every old finding a status

Go by ID through the whole ledger: **fixed**, **partly fixed**, **open** or **accepted**, each with evidence.

- Run the original attack again, then variants of it. Reading the fix is not enough: it often covers the one spelling
  that was reported.
- "Nobody reported it this time" is not "fixed".
- For a guard, compare it with the real tool over many inputs, with the old guard as the control.
- Count the statuses from the list, not from an agent's summary.

## 4. Look for what a review of one change cannot see

- **Drift:** the code no longer matches the design or a decision, though each step was reasonable.
- **Worn-down guarantees:** one that held when it shipped, weakened later by a change that looked local.
- **The same workaround in several places:** a type or a function that should exist and doesn't.
- **A fix in one place, not its siblings.**
- **A growing public contract:** commands, flags and fields added to solve internal problems.
- **Security that decayed:** a check that can no longer be reached, that fails open, or that a newer path goes around.

Divide a full audit by area of the code, not by lens, with each area read by one agent for correctness, security, tests
and the language's idioms. Give each agent the settled points, the findings still open, the limits of the machine and
its own scratch directory. Ask each what it read in full, what it did not reach, and which attacks failed.

## 5. Check before you report

- Reproduce the most serious findings yourself. An agent asked to confirm findings confirms nearly all of them, so its
  agreement ranks nothing.
- Read what each agent says it covered. One that failed can hand in an empty report that counts as done.
- See the control fail before you believe a pass, and check that a mutated value really changed.
- Try the fix you propose. It can do nothing.

A finding needs a concrete input or state, the wrong result, and who it hurts. Several cases with one cause are one
finding with several places.

## 6. Report

Write the full report to a file, and answer with a summary:

1. The revision, what changed since the last one, and the counts by status.
2. New findings, worst first: what is wrong, the evidence you ran, how far it reaches, and the smallest fix.
3. **Fix now**, and **accept on purpose** with the reason, so it is not argued again.
4. What you did not cover, and why. An audit that seems complete and isn't is worse than a narrow one that says so.

Then update this project's ledger, and no other: the repository, the revision, every ID with its status, and what made
this round wrong or slow.
