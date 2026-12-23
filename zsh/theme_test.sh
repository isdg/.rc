#!/usr/bin/env bash
# Expands the theme's caret as the prompt does, in each vi mode and colour
# mode, for a user and for root; then types into an interactive zsh with
# rc.d/17-vimode.zsh and checks the caret each new line starts with.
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
    check "$theme: normal" "$" "$(caret someone cmd $theme)"
done
check "no vi mode: the normal caret" "$" "$(caret someone '' dark)"
check "root: insert" "@" "$(caret root ins dark)"
check "root: normal" "#" "$(caret root cmd dark)"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/.zshrc" <<EOF
source "$repo/zsh/rc.d/01-options.zsh"
source "$repo/zsh/rc.d/17-vimode.zsh"
source "$repo/zsh/isg.zsh-theme"
PROMPT='caret=\$(__isg::current_caret)='
EOF

cat > "$tmp/drive.zsh" <<'EOF'
zmodload zsh/zpty
zpty sh 'zsh -i'
zpty -r sh out '*caret=*=*'
zpty -wn sh $'\e'
zpty -r sh out '*caret=*$*=*'
zpty -wn sh $1
zpty -r sh out '*caret=*=*'
print -r -- $out
zpty -d sh
EOF

# fresh <key>: Esc, then the key; the caret of the line that follows.
fresh() {
    HOME="$tmp" ZDOTDIR="$tmp" zsh -f "$tmp/drive.zsh" "$1" |
        sed $'s/\e\\[[0-9;?]*[a-zA-Z]//g' |
        sed -n 's/.*caret=\(.\)=.*/\1/p' | tail -1
}

check "Enter in normal: the next line is insert" ">" "$(fresh $'\r')"
check "Ctrl+C in normal: the next line is insert" ">" "$(fresh $'\x03')"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
