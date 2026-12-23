---
name: blast-radius
description: Use when asked what a change could break beyond its diff ("blast radius of X", "what could this break", "is this safe"). Proves the facts the change is safe because of by running real code.
---

# Blast radius

Find what a change breaks somewhere else, before it ships. Listing the
callers is not the job: grep does that in a second. The job is the breakage
grep won't show.

## Prove, don't argue

A writeup that sounds right reads the same whether it is true or not. So
find the few facts the change is safe because of, and take each as far
down this ladder as is cheap:

1. **Asserted.** You said so. Worth nothing alone.
2. **Pointed.** A real `file:line`, or the library's own source.
3. **Argued.** You walked the failure case step by step; it can't happen.
4. **Ran.** A script or test calls the real code and fails loudly if you
   are wrong. Usually a few lines importing the library the app ships.
5. **Reproduced.** Seen in the running app.

Say for each fact where it stopped.

## Steps

1. **Read the change:** the diff, the symbols it adds, changes and
   deletes, and what it now does that the diff doesn't spell out.
2. **Find the safety facts.** A risky-looking change is usually safe
   because of one fact ("eviction only drops entries no request holds"),
   sometimes a few that must all hold. If they hold, most risks clear at
   once. Spend the time here, not on a long list of maybes.
3. **Look where grep stops.** The source of the library you call, at its
   pinned version and with any local patch. When things run: ordering,
   async, teardown, signals. What a symbol search misses: JSON an API
   returns, a DB column, a wire format, a file another tool reads, a flag,
   an env var, code several hops downstream.
4. **Weigh each risk honestly:** how likely, how bad. Cite real
   `file:line`; a search that finds nothing is an answer too. Never invent
   a caller or an API.
5. **Run the proof.** Write the script or test against the real code, in
   a scratch copy, run it and paste what happened.
6. **Second opinion, only when asked:** give `codex exec` the same
   question without your answer, and merge what it finds.

## Report

- **What it does,** including the part that isn't obvious.
- **Safety facts,** each with its rung on the ladder and its proof, or
  *unproven*.
- **Risks:** how each breaks, `file:line`, likelihood and cost, how to
  check. Proof for the ones that matter.
- **Cleared:** what you checked and why it is fine.
- **Before landing:** the cheapest test or repro that would catch the real
  bug, including the script you wrote.
