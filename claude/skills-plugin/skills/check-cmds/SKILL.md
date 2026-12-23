---
name: check-cmds
description: Use when the user asks for commands to check the current work themselves ("give me the cmds", "give me the cmd for this", "show me the diff", "how do I check this"), to print a few they can paste into another tmux pane.
---

# Check commands

The user pastes these into another tmux pane. Print a few at most: the
diffs that matter most, then what proves the change works.

```bash
# Russian Ctrl and Alt keys now reach programs as Latin
git -C ~/.rc-main diff 7cbd855..3394aab -- tmux/russian.sh
# its test; passes now
bash ~/.rc-main/tmux/russian_test.sh
```

- **Say why, then the command.** One short comment above each command, in
  one `bash` block.
- **Pick, don't list.** Any range that shows the change will do. Usually
  it is the branch with its uncommitted work:
  `git -C <worktree> diff --merge-base origin/main -- <file>`. Git leaves
  untracked files out of a diff: give `bat <file>` for a new one.
- **Any directory.** Use `git -C` and `~/` paths, never a `cd` line.
- **One short line each,** about 80 columns, so it survives copying.
  Shorten a deep path to its directory or a quoted pattern that matches
  only that file: `-- '*/test_hire_voice.py'`.
- **Scripts only for loops and several steps,** never for width alone.
  Write them in the session's temp directory, or one from
  `mktemp -d /tmp/cmds.XXXXXX` if it has none, and print
  `bash <full path>`, with a comment saying what it does.
- **Run the read-only ones first,** so nothing printed is broken or
  empty. The user's zsh has `extended_glob` on: quote a revision with
  `^`, as in `'HEAD^'`.
