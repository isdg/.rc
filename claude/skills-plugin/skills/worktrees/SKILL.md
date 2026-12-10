---
name: worktrees
description: Use when creating, entering, finishing or removing a git worktree, when a session, subagent or workflow runs in one, or before the first push from a wt/ branch.
---

# Worktrees

- **Where they go.** Claude Code uses the dotfiles worktree hook to place
  its checkouts at `~/<repo>-<name>` on branches `wt/<name>` from origin's
  default branch. For a manually created worktree on this setup, including
  from Codex, call the same helper with the repository's working directory:

  ```sh
  jq -nc --arg cwd "$PWD" '{cwd: $cwd}' |
      bash "$HOME/.claude/hooks/worktree.sh" create
  ```

  Codex-managed worktrees use Codex's own lifecycle. Use the existing
  checkout when a session already has one. Rename hook-created
  `wt/<name>` branches to `<type>/<scope>/<slug>` before their first push.
  The helper's sweep checks Claude sessions. Lock a hook-created worktree
  while Codex is using it and release your lock when leaving.
- **Done means upstream.** Before you finish, commit and push everything
  worth keeping. A worktree is garbage once it is clean and every commit is
  on a remote or already merged (squash merges count).
- **Collect your own garbage.** Use `ExitWorktree` in Claude Code or the
  owning client's worktree controls when available. For a named worktree
  made by the dotfiles helper, its `remove` action takes
  `{"worktree_path": "/absolute/path"}` on stdin. Check for local work
  first. The helper's `gc --dry-run` lists its clean, unlocked, upstream
  worktrees that are at least a day old and idle in Claude Code.
- **Never remove work.** Don't delete a worktree with uncommitted or
  unpushed changes, or one the hook didn't make (the main checkout, a
  pooled worktree). Neither the hook nor the sweep will.
