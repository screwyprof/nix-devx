# Looking at a document

Probes per level, neighbours that get mixed up, notes per kind of document, and an example. For a set of documents,
check each one and then the set: clashes between pages show only there.

## Signs per level

**Disorganized**
- Passages written for something else: "as we discussed last quarter", or terms of another system.
- Two places that give different numbers, defaults or advice. Quote both halves together.
- Leftovers of an earlier state: old names, old screenshots, "coming soon" for what has shipped.
- Steps to follow, facts to look up, reasons and a record of decisions, mixed without seams.

**Consistent**
- Make a list of the terms. One concept with several names is annoying. One name for several concepts is dangerous:
  readers merge things that are not the same.
- Sections of the same rank are built the same way, so that a reader who learned one can find things in the next.
- Depth fits importance. Nine paragraphs on a minor flag and one sentence on the destructive one sends the wrong signal.
- Headings, lists, code blocks, units, and how the reader is addressed.

**Cohesive**
- List what must be understood before what, and compare that with the order. Every inversion is a place to stall.
- Follow each promise ("three reasons", "see below") to where it is kept.
- A claim and its evidence far apart only connect if something points from one to the other.
- Read the last sentence of a section and the first of the next. "Next, let's discuss X" is a label, not a connection.
- Does the ending put together what the body built, or does it bring in something new?

**Coherent**
- For each section, one line: what does it do for the intent? No answer means it goes on the list of cuts.
- Walk with the reader to the end and predict what they do next.
- What do they need that is not here? Say what its absence blocks.
- Two intents in one: ten pages that persuade and two that instruct, or a summary for someone the rest is not for. Say
  which one this document should keep, and where the other goes.
- Many sentences about the document itself ("in this section we will") hold together by hand what the order should.

## Neighbours that get mixed up

- **Disorganized or inconsistent?** Would the parts belong together once they looked alike? If so, they are
  inconsistent. A chair does not become a gear by being painted the same colour.
- **Consistent or cohesive?** Parallel sections that can be read in any order are consistent, not cohesive. Don't judge
  by the looks. Take one out and see whether anything notices.
- **Cohesive or coherent?** A tight argument for a conclusion that the reader has no use for is cohesive only.
- **Something is missing.** If the document tries to make the connection and fails, it is not cohesive. If it does not
  try, but the intent needs it, it is not coherent.
- **Two documents, or one with several readers?** A reference page may serve several on purpose. That works when each
  finds their part from the headings and can skip the rest. Split when one has to read through the other's part.

## Kinds of document

- **Spec, RFC, design:** reviewers must be able to approve or object. Look for alternatives that are not mentioned and
  trade-offs that nobody can decide on. Persuading approvers and instructing implementers are two intents.
- **README, guide, docs site:** follow the steps literally and note where you stop. Run only what is safe to run, as
  `SKILL.md` says, and trace the rest. Across pages: the same terms, the same order, one way to install.
- **Essay, report:** the chain is claim, evidence, next claim. Interesting sections that don't carry it are the cuts.
- **Slides:** each one should make the next one land. What does the audience do after the meeting? Slides to present and
  slides to read are two documents.
- **Runbook, policy:** read it as someone tired at three in the morning. They work from top to bottom, and a name that
  covers two things becomes an incident.

## Example

Twelve pages of "Data retention guidelines" for engineers. Tidy, and reviewers keep sending it back.

**A weak review:** "Headings differ in sections 3, 5 and 7. 'Retention period' and 'TTL' are both used. Section 4 is
long. Add a summary." All true, and after all of it the document still comes back.

**A better one:**

**Intent** (assumed): an engineer can set the right retention for the data of their service without asking legal.
**Verdict:** consistent for the most part. Not coherent: they still have to ask.

- **Coherent:** nothing says which category a dataset falls into. The categories are defined in legal terms, so the
  engineer asks legal, which is what the document should prevent. → Add a path from what they can see in the data to a
  category.
- **Coherent:** pages 1 to 6 argue that the policy is sound, to someone who only has to apply it. → Two paragraphs and a
  link.
- **Cohesive:** section 9 uses `retention_class`, section 11 explains it. → Swap them.
- **Consistent:** "retention period", "TTL" and "expiry window" are one thing, so a search finds a third of it. → Pick
  one.

**Fix in this order:** the path to a category, the split, the swap, the term. The headings can wait until the shape has
settled. **Cut:** the history of the regulation, which is good, and belongs with the legal argument. **Keep:** the table
on page 8, and build the document around it.
