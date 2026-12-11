#!/usr/bin/env bash
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

repo="$scratch/repo"
default_themes="$scratch/home/.codex/themes"
custom_home="$scratch/custom codex"
mkdir -p "$repo/sh" "$repo/codex" "$scratch/bin" \
    "$default_themes" "$custom_home/themes" "$scratch/home/.config/ghostty"
cp "$here/"{toggle_theme.sh,mascots.sh} "$repo/sh/"
cp -R "$here/../codex/themes" "$repo/codex/"
cp "$here/../codex/config.toml" "$scratch/home/.codex/config.toml"
printf '#!/bin/sh\nexit 0\n' > "$scratch/bin/tmux"
chmod +x "$scratch/bin/tmux"

toggle() {
    env -i "PATH=$scratch/bin:$PATH" "HOME=$scratch/home" \
        "XDG_CONFIG_HOME=$scratch/config" "$@" bash "$repo/sh/toggle_theme.sh"
}

active="$default_themes/vs-active.tmTheme"
toggle > "$scratch/status"
[ -L "$active" ]
[ "$active" -ef "$repo/codex/themes/vs-dark.tmTheme" ]
grep -Fq $'codex\e[0m  next start' "$scratch/status"

toggle "CODEX_HOME=$custom_home" > /dev/null
custom="$custom_home/themes/vs-active.tmTheme"
[ -L "$custom" ]
[ "$custom" -ef "$repo/codex/themes/vs-light.tmTheme" ]
[ "$active" -ef "$repo/codex/themes/vs-dark.tmTheme" ]

toggle > /dev/null
toggle > /dev/null
[ "$active" -ef "$repo/codex/themes/vs-light.tmTheme" ]
cmp "$here/../codex/config.toml" "$scratch/home/.codex/config.toml"

rm "$active"
printf '%s\n' 'custom theme' > "$active"
toggle > "$scratch/status"
[ "$(cat "$active")" = 'custom theme' ]
grep -q 'link error' "$scratch/status"
echo "Codex theme toggle passed"
