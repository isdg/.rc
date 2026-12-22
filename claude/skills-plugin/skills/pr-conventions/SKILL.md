---
name: pr-conventions
description: Use when opening a pull request, deciding how to size or split a change, sequencing multi-part work across PRs, or naming a branch.
---

# PR conventions

Land each change on its own branch, then open a pull request (ready for
review, not draft) with the `gh` CLI, and use `gh` for all PR management —
creating, updating, checking status. Reviewing a PR (comments, a summary) is
fine; merging it is the user's.

A PR keeps its commits: the user merges with a merge commit, never a squash.
So each commit is one step a human can review on its own, with a title of at
most 50 characters (`type(scope):` included) and a body saying why. A review
correction is a new commit on top, titled for what it corrects: one
correction per commit, never a catch-all "review fixes" commit. Once pushed,
never amend or force-push. The PR as a whole must pass the repo's checks.

Keep pull requests small and type-focused so they stay reviewable. Size
expectations depend on the PR *type*:

- **Feature** — roughly **200–450 added lines AND few deletions** (net-positive
  new code; keep both sides small). If building the feature makes other code
  dead, do that removal in a **separate cleanup PR** — don't bundle large
  deletions into a feature PR.
- **Cleanup / removal** — ~0 adds, deletions any size (deletes are cheap to
  review).
- **Refactor** — roughly equal adds/deletes (net ≈ 0).
- **Pure rename/move** — large diff but trivial; call it out in the description.

When implementing multi-part work, plan it up front as small PRs and sort
the parts by dependency:

- **Dependent parts stack.** Each PR branches from the one before it and
  targets that branch (e.g. foundation → UI → cleanup), so the whole stack is
  open for review at once — don't wait for a merge to start the next PR.
- **Independent parts go in parallel.** Branch them from `main` and open them
  side by side; never thread them into a stack they don't depend on.
- **Merge from the head of the stack.** The user merges the first PR (the one
  targeting `main`) first, then the next — never the last PR first, which
  would fold the stack into its parent branch instead of `main`. After each
  merge, retarget the next PR (`gh pr edit --base main`); merge `main` into
  it only on a conflict, and push normally. Never rebase or force-push a
  pushed branch.

If a feature (or any change) can't fit in one reasonably-sized PR, **propose a
split up front** — break it into a sequence of PRs and include **tests at each
intermediate step** so every PR is independently verifiable and safe to merge
before the next one lands.
*Added* lines are the real review cost, so bound them; but a feature shouldn't
also carry heavy deletions.

## Branch naming

Name every branch `<type>/<scope>/<slug>` — e.g. `fix/scribe/pagination`,
`chore/general/tests`.

- **type** — the change kind: `feat`, `fix`, `refactor`, `chore`, `cleanup`,
  `docs`.
- **scope** — the affected area/component (e.g. `scribe`); use `general` when
  no single scope fits.
- **slug** — a short kebab-case description of the change (e.g. `pagination`,
  `tests`).

## Size scale

Use *added + changed* lines as the size signal; **deletions count much less**
(a mostly-deletion PR is cheap to review and is a healthy sign, not a risk).

- **XS** 0–9 · **S** 10–49 · **M** 50–249 · **L** 250–999 · **XL** 1000+

The scale applies to each commit: aim for **S–M**, and treat an **L/XL**
commit as a signal to split it into steps. A PR adds its commits up and stays
within its type's range above: five 90-line commits, each reviewed on its own,
beat one 250-line commit.

## PR etiquette

- **One logical change per PR** — one feature, one fix, or one refactor. Never
  bundle unrelated changes.
- **Good description** — first line = summary; the body follows the commit
  body style (plain text, backticks around code), since it becomes the merge
  commit's message. Avoid bare "fix bug"-style messages.
- **Improve-the-codebase bar** — approve/merge when the PR clearly improves
  things; don't hold out for perfection.
- **Big moves/renames** are low-risk despite huge diffs — say "this is just a
  move" in the description so the size doesn't alarm the reviewer.
