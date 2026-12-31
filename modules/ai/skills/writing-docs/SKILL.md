---
name: writing-docs
description: Decide what goes into a document, what to leave out and where it belongs, before and while writing it. Use when writing or restructuring documentation, a README, agent rules such as CLAUDE.md, design notes or a decision record. To review something that is already written, use glazkov.
license: MIT
---

# Writing docs

A document is finished when its reader can do what it is for, not when it is complete or tidy.

1. **Name the intent.** One sentence: who reads this, and what can they do afterwards? If you can't write it, don't
   write the document yet.
2. **One reader, one kind of document.** Steps to follow, facts to look up, reasons, and rules for an agent serve
   different moments. Put them in different places and link them. Progress notes belong in none of them.
3. **Look for its home.** Every fact has one place. If it is already written somewhere, link to it or move it: of two
   copies, one will be wrong soon.
4. **Write what the reader needs, in the order they need it.** The thing they came for goes first. Explain a word before
   you use it, or use a plainer one.
5. **Cut.** For each part ask what it does for the intent. Good text that does nothing for it moves to where it does, or
   goes. This is the step people skip.
6. **Check the claims.** Try the commands, open the links, look up the names. Read a command before you run it. Run it
   only if it changes nothing, or if everything it writes, logs and caches included, lands in a throwaway copy.
   Otherwise follow it by reading, and say in your answer, not in the document, that you did not run it. Describe what
   is there, not what is planned.
7. **Make it uniform last**, in the style the project already has. A tidy page that nobody can use is still useless.

Then read it once as that reader. Where you stall, they will too. If they would still have to ask someone, the document
is not done.

For rules that an agent follows: say when the rule applies and how to tell that it was followed, give the reason in a
few words, and sharpen an existing rule before adding one. The longer the file, the less of it is followed.

The idea behind steps 1, 5 and 7 is Dimitri Glazkov's [Consistency, cohesion, and
coherence](https://glazkov.com/2021/09/06/consistency-cohesion-and-coherence/).
