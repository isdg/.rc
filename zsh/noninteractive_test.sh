#!/usr/bin/env bash
# Sources .zshrc from a non-interactive zsh, as Claude Code does for its
# snapshot, and checks that no alias or function there breaks a script.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT

unset ZSH_BARE GHOSTTY_RESOURCES_DIR ${!XDG_@}
export HOME="$tmp" ZDOTDIR="$tmp" PATH="$tmp/bin:$PATH"
mkdir -p "$tmp/bin" "$tmp/.local/bin"
for cmd in dd pr sd; do
    printf '#!/bin/sh\n' > "$tmp/bin/$cmd"
    chmod +x "$tmp/bin/$cmd"
done
ln -s "$repo/zsh/.zshrc" "$tmp/.zshrc"
echo 'export FROM_LOCAL=1' > "$tmp/.zshrc.local"

fails=0
check() {
    local what="$1" want="$2" got="$3"
    if [ "$got" = "$want" ]; then
        echo "ok   $what"
    else
        echo "FAIL $what: want '$want', got '$got'"
        fails=$((fails + 1))
    fi
}

sourced() {
    zsh -c 'source ~/.zshrc > ~/startup 2>&1; eval "$1"' zsh "$1" \
        2>&1 < /dev/null || true
}

check "no alias is left" 0 "$(sourced 'print ${#aliases}')"
check "an alias's name can be a function" "mine 1" \
    "$(sourced 'c() { print mine $1; }; c 1')"
check "an unmatched glob stays literal" "--include=*.zzz" \
    "$(sourced 'print -r -- --include=*.zzz')"
check "other functions stay" "vv: function" "$(sourced 'whence -w vv')"
check "PATH is set up" 1 \
    "$(sourced 'print ${#${(M)path:#$HOME/.local/bin}}')"
check ".zshrc.local is read" 1 "$(sourced 'print $FROM_LOCAL')"
check "startup prints nothing" "" "$(sourced 'cat ~/startup')"

check "sd may have no completion" "" "$(zsh -fc '
    autoload -Uz compinit && compinit -D
    unset "_comps[sd]"
    source $1' zsh "$repo/zsh/palace.zsh" 2>&1 < /dev/null || true)"

# A function may wrap the binary it hides, through `command NAME`.
check "no function hides a binary" "" "$(sourced '
    for name in ${(ok)functions:#_*}; do
        whence -p -- $name > /dev/null || continue
        [[ $functions[$name] == *"command $name"* ]] || print -r -- $name
    done')"

check "an interactive shell keeps its aliases" "c=claude" \
    "$(zsh -ic 'alias c' 2> /dev/null < /dev/null | tail -1)"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
