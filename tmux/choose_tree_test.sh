#!/usr/bin/env bash
# Renders the choosers (@choose-tree-format in rc.d/02-keys.conf) on a
# throwaway server and checks their columns line up. Tree mode draws only
# for a real terminal client, so an outer server hosts it and captures it.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
fails=0

check() {
    local what="$1" want="$2" got="$3"
    if [ "$got" = "$want" ]; then
        echo "ok   $what"
    else
        echo "FAIL $what: want $want, got $got"
        fails=$((fails + 1))
    fi
}

unset TMUX
export HOME="$tmp/home" TMUX_TMPDIR="$tmp"
mkdir -p "$HOME/.config/rc/tmux"
ln -s "$repo/tmux/.tmux.conf" "$HOME/.tmux.conf"
ln -s "$repo/tmux/rc.d/01-aliases.conf" "$HOME/.config/rc/tmux/"
ln -s "$repo/tmux/rc.d/02-keys.conf" "$HOME/.config/rc/tmux/"
outer() { tmux -L outer -f /dev/null "$@"; }
trap 'outer kill-server 2>/dev/null || true
      tmux kill-server 2>/dev/null || true; rm -rf "$tmp"' EXIT

tmux new -d -s rc \; new -d -s cosmos/main/monitoring \; \
    new -d -s cosmos/main
for _ in $(seq 10); do tmux new-window -d -t cosmos/main; done
tmux rename-window -t rc:0 zsh \; select-pane -t rc:0 -T '~/.rc' \; \
    new-window -d -t rc:1 -n nvim:NvimTree_1 \; \
    select-pane -t rc:1 -T NvimTree_1
outer new -d -x 100 -y 30 "env -u TMUX tmux attach -t rc"
for _ in $(seq 50); do
    [ -n "$(tmux list-clients)" ] && break
    sleep 0.1
done

# Waits for $2 lines matching $1, then keeps the screen in $rows, less the
# status line, which repeats the pane title.
capture() {
    for _ in $(seq 50); do
        rows="$(outer capture-pane -p | sed '$d')"
        [ "$(printf '%s\n' "$rows" | grep -c -- "$1")" -eq "$2" ] && break
        sleep 0.1
    done
}
column() {
    printf '%s\n' "$rows" | grep -- "$1" |
        awk -v at="$2" '{ print index($0, at) }'
}

tmux sessions -t rc
capture ' windows' 3
want="$(column '+ rc:' ' windows')"
check "11 windows lines up with 1" \
    "$want" "$(column '+ cosmos/main:' ' windows')"
check "long name lines up" "$want" "$(column monitoring ' windows')"

tmux send-keys -t rc q \; windows -t rc
capture NvimTree_1 1
check "window titles line up" \
    "$(column '"~/.rc"' '"')" "$(column '"NvimTree_1"' '"')"
colons="$(printf '%s\n' "$rows" | grep -e '"~/.rc"' -e '"NvimTree_1"' |
    grep -c ': "' || true)"
check "no colon before a title" 0 "$colons"
counts="$(printf '%s\n' "$rows" | grep -c '[0-9] windows' || true)"
check "no window counts in prefix w" 0 "$counts"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
