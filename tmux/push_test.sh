#!/usr/bin/env bash
# Pushes a pane to another session with the moves table's s and S
# (rc.d/10-layer.conf) through a real client on a throwaway server, and
# checks the client follows the pane there.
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
for f in 01-aliases 02-keys 10-layer; do
    ln -s "$repo/tmux/rc.d/$f.conf" "$HOME/.config/rc/tmux/"
done
outer() { tmux -L outer -f /dev/null "$@"; }
trap 'outer kill-server 2>/dev/null || true
      tmux kill-server 2>/dev/null || true; rm -rf "$tmp"' EXIT

# Waits until the client shows $1, as session:pane.
wait_on() {
    for _ in $(seq 50); do
        [ "$(where)" = "$1" ] && return
        sleep 0.1
    done
}
where() { tmux display -p -c "$(tmux list-clients -F '#{client_name}')" \
    '#{session_name}:#{pane_id}'; }

# Session a holds the pane to push beside another; b and c take it.
tmux new -d -s a \; split-window -d -t a \; new -d -s b \; new -d -s c
outer new -d -x 100 -y 30 "env -u TMUX tmux attach -t a"
for _ in $(seq 50); do
    [ -n "$(tmux list-clients)" ] && break
    sleep 0.1
done
pane="$(tmux display -p -t a '#{pane_id}')"
client="$(tmux list-clients -F '#{client_name}')"

# p then S or s, from wherever the pane is now.
moves() {
    tmux switch-client -c "$client" -t "$pane" \; \
        switch-client -c "$client" -T moves
    outer send-keys "$1"
    sleep 0.3
}

# The tree sorts by name, every row with an M-<letter>. From a, with two
# panes: a, its window, its two panes, then b on M-e.
moves S
outer send-keys M-e
wait_on "b:$pane"
check "p S to a session follows the pane there" "b:$pane" "$(where)"

# From b, a's window holds one pane, its third row: M-c.
moves S
outer send-keys M-c
wait_on "a:$pane"
check "p S to a pane follows the pane there" "a:$pane" "$(where)"
check "it joined that pane's window" 2 \
    "$(tmux list-panes -t "$pane" | wc -l | tr -d ' ')"

if [ -n "$(tmux display -p '#{switch-mode-match-style}')" ]; then
    moves s
    outer send-keys c Enter
    wait_on "c:$pane"
    check "p s follows the pane to its session" "c:$pane" "$(where)"
fi

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
