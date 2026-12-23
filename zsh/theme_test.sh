#!/usr/bin/env bash
# Expands the theme's caret as the prompt does, in each vi mode and colour
# mode, for a user and for root.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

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

caret() {
    zsh -f -c '
        autoload -Uz colors && colors
        id() { [[ $2 == root ]] && echo 0 || echo 501 }
        source "$1/zsh/isg.zsh-theme"
        USER=$2 VI_MODE=$3 ISG_THEME_MODE=$4
        setopt prompt_subst
        print -rP -- "\$(__isg::current_caret)"
    ' _ "$repo" "$@" | sed $'s/\e\\[[0-9;]*m//g'
}

for theme in dark light; do
    check "$theme: insert" ">" "$(caret someone ins $theme)"
    check "$theme: normal" "%" "$(caret someone cmd $theme)"
done
check "no vi mode: the normal caret" "%" "$(caret someone '' dark)"
check "root: insert" "@" "$(caret root ins dark)"
check "root: normal" "#" "$(caret root cmd dark)"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
