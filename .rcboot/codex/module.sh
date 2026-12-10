#!/usr/bin/env bash
# Module: Codex CLI config, instructions, hooks, rules and skills.

local f codex_dir="${CODEX_HOME:-$HOME/.codex}"
# Linked though Codex rewrites it (project trust, hook hashes): those writes
# land in the repo on purpose.
for f in config.toml AGENTS.md hooks.json hooks/plan-grill.sh hooks/shell-history.py \
    hooks/worktree.sh; do
    link "codex/$f" "$codex_dir/$f"
done

for f in "$DOTFILES_DIR"/codex/rules/*.{md,rules}; do
    [ -f "$f" ] || continue
    link "codex/rules/${f##*/}" "$codex_dir/rules/${f##*/}"
done

for f in "$DOTFILES_DIR"/codex/skills/*/; do
    [ -f "${f}SKILL.md" ] || continue
    f=${f%/}
    link "codex/skills/${f##*/}" "$HOME/.agents/skills/${f##*/}"
done

link codex/themes/vs-dark.tmTheme "$codex_dir/themes/vs-dark.tmTheme"
link codex/themes/vs-light.tmTheme "$codex_dir/themes/vs-light.tmTheme"
