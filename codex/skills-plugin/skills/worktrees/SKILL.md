---
name: worktrees
description: Use when opening, working in, or finishing a Git worktree in Codex, or before publishing work from a temporary branch.
---

# Worktrees

- **Use the session's checkout.** Check `git worktree list` and the current
  branch. Reuse an isolated checkout assigned to the session. A new
  session gets its own from `cxw`: `~/<repo>-<word>-<hex>` on branch
  `wt/<word>-<hex>`, cut from origin's default branch. Codex picks the
  path itself for `/worktree` and `codex --worktree`: use those only when
  asked.
- **Preserve the base.** Start from the branch or commit the task depends
  on. A follow-up to local work may require the local branch. If you
  create a checkout manually, use `git worktree add` with that explicit
  base at `~/<repo>-<word>-<hex>`: a random line of
  `~/.rc/postfix/git/literatura.txt` and `openssl rand -hex 2`, unless the
  repository has its own naming rules. Rename a temporary
  `wt/<word>-<hex>` branch to `<type>/<scope>/<slug>` before its first
  push.
- **Keep work safe.** Check status, including untracked files, and verify
  that commits have landed or are on a remote before cleanup. Use Codex's
  lifecycle controls for Codex-managed checkouts. Preserve worktrees with
  uncommitted or unpushed work, and leave manually created or shared
  checkouts in place.
