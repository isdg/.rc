#!/usr/bin/env bash
# ensure_commands fails on a missing required command of the level, and only
# reports missing optional ones or those of higher levels.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fails=0
source "$here/commands.sh"

# with <command...>: a PATH holding only stubs of these commands.
with() {
    rm -rf "$tmp/bin" && mkdir "$tmp/bin"
    local c
    for c in "$@"; do
        printf '#!/bin/sh\n' > "$tmp/bin/$c" && chmod +x "$tmp/bin/$c"
    done
}

# run <level>: ensure_commands at that level, on the stubs alone.
run() {
    (PATH="$tmp/bin" RC_LEVEL="$1" ensure_commands) > "$tmp/out" 2>&1
}

check() {
    local what="$1"; shift
    if "$@"; then
        echo "ok   $what"
    else
        echo "FAIL $what"
        fails=$((fails + 1))
    fi
}

core=(zsh git curl wget tmux vim)
with "${core[@]}"
check "level 1 passes on the core alone" run 1
check "...naming the optional mg" grep -q '^\[SKIP\] mg' "$tmp/out"
check "level 2 fails without its tools" eval '! run 2'
check "...naming them" grep -q '^\[FAIL\] fzf not found' "$tmp/out"

with "${core[@]}" fzf rg tig nvim
check "level 3 passes with every required command" run 3

with zsh git curl wget tmux
check "a missing core command fails level 1" eval '! run 1'

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
