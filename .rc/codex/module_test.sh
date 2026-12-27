#!/usr/bin/env bash
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

cp -R "$repo/codex" "$repo/claude" "$scratch"
mkdir -p "$scratch/codex/skills/"{standalone,notes}
touch "$scratch/codex/rules/shared.rules"
touch "$scratch/codex/skills/standalone/SKILL.md"

source "$here/../lib.sh"

link() {
    [ -e "$DOTFILES_DIR/$1" ] || return 1
    printf '%s -> %s\n' "$1" "$2"
}

run_module() {
    local DOTFILES_DIR="$scratch" XDG_CONFIG_HOME="$scratch/config"
    source "$here/module.sh"
}

codex_dir="${CODEX_HOME:-$HOME/.codex}"
run_module | sort > "$scratch/actual"
sort > "$scratch/expected" <<EOF
codex/config.toml -> $codex_dir/config.toml
codex/AGENTS.md -> $codex_dir/AGENTS.md
codex/hooks.json -> $codex_dir/hooks.json
codex/hooks/plan-grill.sh -> $codex_dir/hooks/plan-grill.sh
codex/hooks/shell-history.py -> $codex_dir/hooks/shell-history.py
codex/hooks/worktree.sh -> $codex_dir/hooks/worktree.sh
codex/rules/line-width.md -> $codex_dir/rules/line-width.md
codex/rules/scripts.md -> $codex_dir/rules/scripts.md
codex/rules/rcctl.rules -> $codex_dir/rules/rcctl.rules
codex/rules/shared.rules -> $codex_dir/rules/shared.rules
codex/skills/standalone -> $HOME/.agents/skills/standalone
codex/themes/vs-dark.tmTheme -> $codex_dir/themes/vs-dark.tmTheme
codex/themes/vs-light.tmTheme -> $codex_dir/themes/vs-light.tmTheme
codex/themes/vs-light.tmTheme -> $codex_dir/themes/vs-active.tmTheme
EOF
diff -u "$scratch/expected" "$scratch/actual"

mkdir -p "$scratch/config/isg"
printf '%s\n' dark > "$scratch/config/isg/theme"
run_module | grep -Fx \
    "codex/themes/vs-dark.tmTheme -> $codex_dir/themes/vs-active.tmTheme"

cmp "$repo/AGENTS.md" "$repo/CLAUDE.md"
cmp "$repo/codex/AGENTS.md" "$repo/claude/CLAUDE.md"
echo "Codex module links passed"
