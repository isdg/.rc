#!/usr/bin/env bash
# Presses K in normal mode in an interactive zsh under zsh/zpty, with the
# vi mode of rc.d/17-vimode.zsh, and checks which command run-help gets, the
# line left afterwards and what reaches the history file.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

export HOME="$tmp" ZDOTDIR="$tmp"

cat > "$ZDOTDIR/.zshrc" <<EOF
source "$repo/zsh/rc.d/01-options.zsh"
source "$repo/zsh/rc.d/02-history.zsh"
source "$repo/zsh/rc.d/17-vimode.zsh"
PS1='> '
{
    whence -w run-help run-help-git
    print -r -- \$+aliases[run-help]
    print -r -- \${\${(z)"\$(bindkey -M vicmd K)"}[-1]}
} > "$tmp/startup"
run-help() { print -r -- "\$*" >> "$tmp/help"; }
dump-buffer() {
    print -r -- "\$BUFFER" >> "$tmp/buffers"
    BUFFER=
}
zle -N dump-buffer
bindkey -M viins '^B' dump-buffer
EOF

cat > "$tmp/drive.zsh" <<'EOF'
zmodload zsh/zpty zsh/datetime
tmp=$1 n=0
zpty -b sh 'zsh -i'

drain() { local out; while zpty -rt sh out 2>/dev/null; do :; done }

lines() { REPLY=0; [[ -f $1 ]] && REPLY=$(wc -l < $1); }

wait_for() {
    local deadline=$(( EPOCHREALTIME + 10 ))
    while (( EPOCHREALTIME < deadline )); do
        eval "$1" && return 0
        sleep 0.05
        drain
    done
    return 1
}

# help <keys>: types them and K, then logs the line K hands back.
help() {
    zpty -wn sh "$1"K
    (( ++n ))
    wait_for 'lines $tmp/help; (( REPLY >= n ))' || return 1
    zpty -wn sh $'\C-b'
    wait_for 'lines $tmp/buffers; (( REPLY >= n ))' || return 1
    zpty -wn sh $'\r'
}

wait_for '[[ -f $tmp/startup ]]'
help $'git status\e'
help $'print a | cat -n\e0fc'
zpty -wn sh $'print logged\r'
wait_for 'grep -q "print logged" $tmp/.zsh_history 2>/dev/null'
zpty -d sh
EOF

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

zsh -f "$tmp/drive.zsh" "$tmp"
start() { sed -n "$1p" "$tmp/startup"; }
help() { sed -n "$1p" "$tmp/help"; }
line() { sed -n "$1p" "$tmp/buffers"; }

check "run-help is zsh's function" 'run-help: function' "$(start 1)"
check "its git helper is loaded" 'run-help-git: function' "$(start 2)"
check "the alias to man is gone" 0 "$(start 3)"
check "K is run-help" run-help "$(start 4)"
check "K helps with the command" git "$(help 1)"
check "the line comes back" 'git status' "$(line 1)"
check "in a pipeline, the one under the cursor" cat "$(help 2)"
check "that line comes back too" 'print a | cat -n' "$(line 2)"
check "other commands still reach history" 1 \
    "$(grep -c 'print logged' "$tmp/.zsh_history")"
check "run-help does not" 0 \
    "$(grep -c 'run-help' "$tmp/.zsh_history" || true)"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
