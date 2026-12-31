---
name: glazkov
description: Find out why something people read or use does not hang together, and what to cut. Diagnoses four levels of organization (disorganized, consistent, cohesive, coherent) in a document or in a surface such as a command line, an API, a config format or a set of options. Use when asked whether a spec, README, guide, report or deck flows, holds up or has the right structure, or whether a CLI, API or config is well designed, consistent or confusing. Not for grammar, line editing, or bugs in code.
license: MIT
argument-hint: "[file, command, API or directory]"
---

# Organization review

A review that notes whatever snags puts a wrong comma next to "this has no reason to exist". Sort problems by the kind
of organization they break instead, so that the one that matters gets fixed first.

It works on two kinds of things:

- **a document**: something people read, from a README to a slide deck, or a set of them;
- **a surface**: something people use, such as a command line, an API, a config format, a module's options or a UI.

The levels are the same for both. What differs is where you look: `references/surfaces.md` for a surface, and
`references/documents.md` for a document longer than a page or two. Read the one you need before you start.

## The four levels

Picture a box of parts.

| Level | The box | Question | Usual repair |
|---|---|---|---|
| **Disorganized** | a gear, a chair, a paperclip | Are these the same kind of thing? | split, delete |
| **Consistent** | matching gears, lying loose | Do the parts match? | rename, align |
| **Cohesive** | gears that turn each other | Does each part do work for another? | reorder, connect, merge |
| **Coherent** | a crane, lifting a beam | Does the whole do what it was meant to do? | cut, refocus, complete |

- **They are kinds, not grades of severity.** A naming clash can hurt more than a missing purpose.
- **They are not steps.** Something useful can be cohesive without being consistent, like a runbook in six voices or a
  tool with odd flags that gets the job done. Check each level by itself.
- **Consistency fools people.** Uniform parts look finished, and they are the easiest thing to review. It is the level
  that gets reported too often.
- **Only the intent tells you to remove something that fits.** The other levels remove what is foreign, or repair. A
  review that proposes no cut has probably skipped the fourth.
- **Coherence shows in what people do**, not on the page. If they finish reading and still ask someone, or use the tool
  and get the wrong result, it is not coherent, however tidy it is.

## 1. Pin the intent

Write one sentence:

> With this, **[who]** can **[do, decide or believe what]**.

Use the author's intent if they gave it. If the thing states its own, quote it and check that it behaves that way: the
gap is often the best finding. Otherwise infer one and put it at the top of the report, marked as an assumption. Ask
only when two readings are equally likely and lead to different fixes.

If nobody can say who it is for and what it is for, say that plainly. It fails the fourth level already.

## 2. Go through it twice

**Read a command before you run it.** Run it only if it changes nothing, or if everything it writes, logs and caches
included, lands in a throwaway copy. Otherwise follow it by reading, and mark it as not run. Open a script's source
early if you need it to judge that.

**First as the person it is for**, at their speed and with their knowledge, before you open its source or anything
around it. Read the document straight through. Use the surface: do its main task from its own help alone, then make a
mistake on purpose. Write down every place where you stall, go back, guess or get surprised. You only get this once,
since the second time you know too much.

**Then as the mechanic.** List the parts, what each is for, and which part needs which.

**Check what it claims.** Try the examples as printed, open the links, compare names and defaults with the real thing. A
claim that is false or an example that fails comes before any level: report it first, as **Wrong**. Mark what you did
not check as an assumption. If you could not do the main task yourself, say so in the verdict, since it then rests on
what the thing says about itself.

**Look for reasons.** Something odd may have been decided: search the decision records, the issues and the history
before you report it. If the reason still holds, leave it out.

## 3. Check each level

A finding that fits two levels goes where its fix is.

For every finding: what breaks, where exactly, and what it does to the person. "The names differ" is a note. "`list`
prints an ID that `delete` does not accept, so people look it up twice" is a finding.

- **Disorganized.** Could these parts be two or three separate things that got merged? Look for different audiences,
  contradictions, and leftovers of an earlier state. Name what belongs as well as what does not.
- **Consistent.** Can people take what they learned in one place to the next? Look for one thing with several names and,
  worse, one name for several things. Difference with a reason is not a finding.
- **Cohesive.** Take one part away in your head. If nothing else has to move, it was never connected.
- **Coherent.** What does each part do for the intent? No answer means it goes on the list of cuts, also when it is
  good. Then follow the person to the end: do they get there, ask someone, guess, or take the risky way?

## 4. Decide what comes first

The verdict names the level that holds the thing back most, because that says what kind of work lies ahead. Then order
the fixes by how much each one helps the intent, not by level. Say so when a fix is premature: don't polish a part that
should go.

Weigh the cost too. A paragraph is free to change. A flag or a field that others depend on is not, so say who would
break, and how to move them.

## Report

```markdown
**Intent:** one sentence, marked if it is an assumption.
**Verdict:** does it do what it is for, and if not, which level holds it back.

**Findings**: what is wrong, then by level
- what breaks, where, what it does to people, the fix

**Fix in this order**
1. which finding, in a few words, and what fixing it unblocks

**Cut**
- what, why it does not serve the intent, and where it belongs instead

**Keep:** what works, so that nobody breaks it.
```

- Make each fix concrete enough to act on: "open section 4 with the cost of the migration", not "improve the flow".
- Leave out a level that is fine, or say so in a few words. Don't invent findings to fill the form.
- When the order is the problem, propose one: the sections in a list, with a line each on what it does for the reader.
- Propose, don't rewrite, unless asked. One short before and after explains more than ten remarks.
- Match the size to the thing. A page or a single command gets a few sentences, not the whole form.

## Source

The levels come from Dimitri Glazkov's [Consistency, cohesion, and
coherence](https://glazkov.com/2021/09/06/consistency-cohesion-and-coherence/) (2021). He credits a colleague for the
four levels and his son for the picture with the gears. The review method is not his.
