#!/usr/bin/env bash
# Expands the theme's caret as the prompt does, in each vi mode and colour
# mode, for a user and for root; then types into an interactive zsh with
# rc.d/17-vimode.zsh and checks each line's caret and when the top line shows.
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
check "root: insert" "#" "$(caret root ins dark)"
check "root: normal" "@" "$(caret root cmd dark)"

user_info() {
    env -u SSH_TTY -u SSH_CONNECTION "$@" zsh -f -c '
        autoload -Uz colors && colors
        source "$1/zsh/isg.zsh-theme"
        [[ -n $FAKE_TTY ]] && TTY=$FAKE_TTY
        print -rP -- "[$(__isg::user_info)]"
    ' _ "$repo"
}
me="$(id -un)" host="$(zsh -f -c 'print -P %m')"
if [ "$(id -u)" != 0 ]; then
    check "user: nothing in your own shell" "[]" "$(user_info FAKE_TTY="$0")"
    check "user: named on another user's tty" "[@$me ]" \
        "$(user_info FAKE_TTY=/)"
fi
check "user: with the host over ssh" "[$me@$host ]" "$(user_info SSH_TTY=x)"

tmp="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
cat > "$tmp/.zshrc" <<EOF
source "$repo/zsh/rc.d/01-options.zsh"
source "$repo/zsh/rc.d/17-vimode.zsh"
setopt no_prompt_sp
export ISGRC="$repo" ISG_MAX_DIR_LEN=999
source "$repo/zsh/rc.d/05-prompt.zsh"
PROMPT='caret=\$(__isg::current_caret)='
EOF

# Types each argument in turn, waiting for a caret after each: Esc's is the
# normal one, any other's a new line's. Prints all the output, or "timeout".
cat > "$tmp/drive.zsh" <<'EOF'
zmodload zsh/zpty zsh/datetime
zpty -b sh 'zsh -i'

# await <pattern>: reads until the output since the last key matches it.
await() {
    local part deadline=$(( EPOCHREALTIME + 10 ))
    out=
    while (( EPOCHREALTIME < deadline )); do
        while zpty -rt sh part 2>/dev/null; do out+=$part; done
        [[ $out == $~1 ]] && { all+=$out; return }
        sleep 0.02
    done
    print timeout
    zpty -d sh
    exit
}

await '*caret=*=*'
for key; do
    zpty -wn sh $key
    if [[ $key == $'\e' ]]; then await '*caret=*%*=*'
    else await '*caret=*=*'
    fi
done
print -r -- $all
zpty -d sh
EOF

plain() {
    sed $'s/\e\\[[0-9;?]*[a-zA-Z]//g; s/\e[=>]//g' | tr -d '\r'
}
drive() {
    (cd "$tmp/a" && HOME="$tmp" ZDOTDIR="$tmp" COLUMNS=80 \
        zsh -f "$tmp/drive.zsh" "$@") | plain
}
mkdir "$tmp/a" "$tmp/b"

last_caret() { sed -n 's/.*caret=\(.\)=.*/\1/p' | tail -1; }
check "Enter in normal: the next line is insert" ">" \
    "$(drive $'\e' $'\r' | last_caret)"
check "Ctrl+C in normal: the next line is insert" ">" \
    "$(drive $'\e' $'\x03' | last_caret)"

# the top lines, by directory; the date marks one
tops() { grep -E '20[0-9]{2}-[0-9]{2}-[0-9]{2} ' | sed -E 's/  .*//'; }
check "top line: once, then only in a new directory" $'~/a\n~/b' \
    "$(drive $'true\r' $'cd ../b\r' $'true\r' | tops)"
check "top line: again after clear" $'~/a\n~/a' \
    "$(drive $'clear\r' $'true\r' | tops)"
check "top line: again after Ctrl+L" $'~/a\n~/a' \
    "$(drive $'\f' $'true\r' | tops)"

git -C "$tmp/a" init -q -b 'x$(touch${IFS}ran)'
branch="$(drive $'true\r' | grep -c 'x\$(touch\${IFS}ran)' || true)"
check "top line: shows a branch named \$(...)" "1" "$branch"
check "top line: never runs it" "" "$(ls "$tmp/a")"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
