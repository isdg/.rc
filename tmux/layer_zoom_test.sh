#!/usr/bin/env bash
# Types the layer's z and Z on a throwaway server: z zooms the focused pane
# and back, Z takes it out into the next window and leaves a lone pane alone.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
fails=0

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

# One window per word: index, panes, * on the current one, Z when zoomed.
layout() {
    tmux list-windows -t s -F \
        '#{window_index}:#{window_panes}#{window_flags}' |
        tr -d '-' | paste -sd' ' -
}

press() {
    local key="$1" want="$2" what="$3" got
    tmux switch-client -c "$client" -T plugins
    outer send-keys "$key"
    for _ in $(seq 50); do
        got="$(layout) $(tmux display -p -c "$client" \
            '#{client_key_table}')"
        [ "$got" = "$want root" ] && break
        sleep 0.1
    done
    if [ "$got" = "$want root" ]; then
        echo "ok   $what"
    else
        echo "FAIL $what: want '$want root', got '$got'"
        fails=$((fails + 1))
    fi
}

tmux new -d -s s 'sleep 600'
outer new -d -x 160 -y 30 "env -u TMUX tmux attach -t s"
for _ in $(seq 50); do
    [ -n "$(tmux list-clients)" ] && break
    sleep 0.1
done
client="$(tmux list-clients -F '#{client_name}')"
tmux set -g base-index 1 \; move-window -r -t s
tmux neww -d -a -t s: 'sleep 600' \; split-window -t s: 'sleep 600'
pane="$(tmux display -p -t s: '#{pane_id}')"

press z "1:2*Z 2:1" "z zooms the pane"
press z "1:2* 2:1" "and puts it back"
press z "1:2*Z 2:1" "zoomed again"
press Z "1:1 2:1* 3:1" "Z takes a zoomed pane out, next to its window"
if [ "$(tmux display -p -t s: '#{pane_id}')" = "$pane" ]; then
    echo "ok   and it keeps the focus"
else
    echo "FAIL the focus went elsewhere"
    fails=$((fails + 1))
fi
press Z "1:1 2:1* 3:1" "a lone pane stays put"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
