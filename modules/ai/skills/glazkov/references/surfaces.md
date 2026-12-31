# Looking at a surface

A surface is what people touch to get something done: commands and flags, functions, endpoints, config keys, module
options, screens. Judge what they meet, not the code behind it.

## What counts as evidence

- The surface itself: `--help` at every level, the signatures, the schema, the defaults, the output, the errors.
- A session with it. Do the main task, then the second most common one. Then a typo, a missing argument, a thing that
  does not exist, the same command twice. Use a throwaway copy for anything that changes state.
- What people do around it: wrapper scripts, aliases, copied snippets, questions, workarounds in the docs. Each one
  shows a place where the surface stops short.

## Signs per level

**Disorganized**
- Parts for different people sit side by side: daily commands next to one-time setup or repair.
- Internal steps are exposed as if they were tasks.
- Two generations live together, and both are documented as current.

**Consistent**
- Make a table of the names: each concept, and what it is called in commands, flags, config, output, errors and docs.
  More than one name per row, or one name in two rows, is a finding.
- The same verb means the same everywhere: `remove` does not delete in one place and detach in another.
- The same flag does the same everywhere, `--force` and `--yes` above all.
- One way to say yes or no, name several things, write a size or a duration, and signal failure.

**Cohesive**
- What one part prints, the next accepts, without editing: names, IDs, paths.
- What one part changes, another shows.
- An error names what to do next, and that command exists and works.
- Settings that only make sense together are set together, or the mistake is reported.
- Take a part away: does a task become impossible, or does nobody notice?

**Coherent**
- The shortest way is the right way. If the safe or correct use needs an extra flag, most people will not use it.
- Defaults fit the person in the intent, not the author's machine.
- Count the steps of the main task. A step that is always the same should not be there.
- A flag or option that nobody passes, or that exists to work around an internal problem, is a cut.
- A thing people keep scripting around the surface is missing from it.
- After success, does the person know it worked? After failure, do they know what state they are in?

## Neighbours that get mixed up

- **Inconsistent or on purpose?** A destructive command that asks for more than its siblings is fine. Look for the
  reason before you report the difference.
- **Missing, or out of scope?** It is missing if the intent cannot be reached without it. Otherwise it is a wish.
- **Confusing, or unfamiliar?** Compare with the tools these people already use. Following a known convention beats a
  better idea that they have to learn.

## Kinds of surface

- **Command line:** people arrive through `--help` and through mistakes, so read the errors as carefully as the help.
  Scripts are users too: exit codes, output that can be parsed, no question when nobody can answer.
- **Library or API:** write the ten lines a new user would write. Look at what the types let them get wrong. The names
  of a module are read together with its members: `users.UserList` says it twice.
- **HTTP API:** the same shape for errors, paging and dates across endpoints. Whether a retry is safe is part of the
  surface.
- **Config format or module options:** what happens with a key that does not exist? Silence is the worst answer. A value
  that is always derived from another one should not be asked for.
- **UI:** the label on the button, the name in the menu and the word in the error are the same word.

## Example

`box` manages small servers: `box create`, `box ls`, `box rm`, `box attach`, `box cfg set`, `box cfg reset` and
`box gc-index`.

**A weak review:** "`cfg` is abbreviated and the others are not. `ls` has no `--json`. Some help texts end in a full
stop." All true, and nobody is helped.

**A better one:**

**Intent** (assumed): a developer gets a working server and is inside it within a minute. **Verdict:** not coherent: a
new server cannot be entered without a step that `create` does not mention.

- **Cohesive:** `create` prints an ID, but `attach` wants a name, which only `ls` shows. Everyone runs `ls` in between.
  → Print the name, and accept both.
- **Coherent:** a new server has no SSH key until `cfg set key` is run, and `attach` then fails with "connection
  refused". Two of the three wrapper scripts in the wiki do only this. → Use the default key in `create`; name the
  missing key in the error.
- **Disorganized:** `gc-index` repairs an internal file and sits among the daily commands. → Run it when needed.
- **Consistent:** `rm` asks for confirmation, `cfg reset`, which loses as much, does not. → Ask in both.

**Fix in this order:** the key, then the name, then the confirmation. The abbreviation can stay: renaming it breaks
scripts and helps nobody reach a server sooner. **Cut:** `gc-index` as a command. **Keep:** `ls`, whose columns answer
what people ask next.
