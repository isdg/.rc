---
name: worktrees
description: Use when opening, working in, or finishing a Git worktree in Codex, or before publishing work from a temporary branch.
---

# Worktrees

- **Use the session's checkout.** Check `git worktree list` and the current
  branch. Reuse an isolated checkout assigned to the session. For a new
  Codex-managed checkout, use `/worktree` in the TUI or `codex --worktree`
  when launching the session.
- **Preserve the base.** Start from the branch or commit the task depends
  on. A follow-up to local work may require the local branch. If you
  create a checkout manually, use `git worktree add` with that explicit
  base and the project's worktree location. Follow the repository's naming
  rules. Rename a temporary `wt/<name>` branch to `<type>/<scope>/<slug>`
  before its first push.
- **Keep work safe.** Check status, including untracked files, and verify
  that commits have landed or are on a remote before cleanup. Use Codex's
  lifecycle controls for Codex-managed checkouts. Preserve worktrees with
  uncommitted or unpushed work, and leave manually created or shared
  checkouts in place.
