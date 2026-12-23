---
name: pr-conventions
description: Use when opening a pull request, deciding how to size or split a change, sequencing multi-part work across PRs, or naming a branch.
---

# PR conventions

Land each change on its own branch, then open a pull request (ready for
review, not draft). Use the `gh` CLI for all PR management: creating,
updating, checking status. Reviewing a PR (comments, a summary) is fine;
merging it is the user's.

## Branch name

`<type>/<scope>/<slug>`, e.g. `fix/scribe/pagination`,
`chore/general/tests`.

- **type**: `feat`, `fix`, `refactor`, `chore`, `cleanup`, `docs`.
- **scope**: the affected area or component; `general` when none fits.
- **slug**: a short kebab-case description of the change.

## Commits

The user merges with a merge commit, never a squash, so a PR keeps its
commits.

- **One step each**, reviewable on its own: a title of at most 50
  characters (`type(scope):` included) and a body saying why.
- **A review correction is a new commit** on top, titled for what it
  corrects: one correction per commit, never a catch-all "review fixes".
- **Once pushed, never amend, rebase or force-push.**

## Size

One logical change per PR: one feature, one fix or one refactor. Its type
sets the size:

| type            | expected size                                       |
| --------------- | --------------------------------------------------- |
| feature         | about 200–450 added lines, few deletions            |
| cleanup         | about 0 added, any number deleted                   |
| refactor        | added and deleted roughly equal                     |
| rename or move  | any size; say "this is just a move" in the PR       |

- **Added and changed lines are the review cost**; deletions count much
  less. Code a feature makes dead goes in a separate cleanup PR.
- **Each commit aims for 10–249 added or changed lines.** At 250 or more,
  split it into steps: five 90-line commits beat one of 450.
- **Too big for one PR: propose the split up front**, with tests at each
  step, so every PR is verifiable and safe to merge before the next.

## Several PRs

Plan multi-part work up front and sort the parts by dependency:

- **Dependent parts stack.** Each PR branches from the one before it and
  targets that branch (foundation → UI → cleanup), so the whole stack is
  open for review at once: don't wait for a merge to start the next.
- **Independent parts go in parallel.** Branch them from `main` and open
  them side by side; never thread them into a stack they don't depend on.
- **Merge from the head of the stack.** The user merges the PR targeting
  `main` first, then the next. Last first would fold the stack into its
  parent branch instead of `main`.
- **After each merge**, retarget the next PR (`gh pr edit --base main`).
  Merge `main` into it only on a conflict, and push normally.

## Before opening

- **The PR as a whole passes the repo's checks.**
- **Description:** the first line is the summary; the body follows the
  commit body style (plain text, backticks around code), since it becomes
  the merge commit's message. Never a bare "fix bug".
