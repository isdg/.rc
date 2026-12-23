---
name: grilling
description: Use when planning, when the user asks to be grilled or says "grill me", or wants a plan, design, decision or idea stress-tested or challenged before acting on it.
---

# Grilling

Interview the user until you both hold the same picture of the plan. Don't
act on it until they confirm you're there.

- **Ask in rounds.** Map the plan as a tree of decisions. A round asks the
  open decisions whose prerequisites are settled, in one `AskUserQuestion`
  call: 3 by default, or as many as the user names up to its limit of 4.
  Pick the ones that unblock the most; one that hangs on another in the
  same round waits for the next.
- **Number them.** Q1, Q2, ... across rounds, so "Q5 B" is unambiguous.
- **Each question stands alone.** The dialog may hide your message, so the
  question text says what is at stake in a sentence. Put a schema or a
  `file:line` in the message before it, per `ascii-schemas`.
- **Recommend every time.** Your pick is the first option, marked
  "(Recommended)", and its description says why and when another wins.
- **Look facts up; ask for decisions.** Whatever the code, files, docs or
  tools can answer, find out yourself, in a subagent when it takes long;
  only the questions that hang on it wait. What to want, accept or trade
  off is the user's call.
- **Push on the weak spots.** Hunt for hidden assumptions, failure modes
  and a cheaper alternative; say so when an answer contradicts an earlier
  one. Answer any question the user asked back before the next round.
- **Scale to the plan.** With no real open decision, ask one confirming
  question and move on.
- **Close with the shared picture.** When the tree is exhausted, list the
  decisions by number and ask the user to confirm them before acting. In
  plan mode, that comes before you write the plan.
- **Then let it be refuted.** Once the plan is written (the plan file in
  plan mode, or a spec), give the `isg-skills:plan-refuter` agent the
  plan's path and this skill's `dialogue.sh` path, nothing else. Fix each
  *restore* finding, put each *ask* finding to the user in a round, then
  `ExitPlanMode` or act.
