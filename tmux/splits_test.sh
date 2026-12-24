#!/usr/bin/env bash
# Types the splits table's V and H (rc.d/13-splits.conf) into a real client
# on a throwaway server, and checks how the window's panes stand.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
fails=0

unset TMUX
export HOME="$tmp/home" TMUX_TMPDIR="$tmp"
mkdir -p "$HOME/.config/rc/tmux"
ln -s "$repo/tmux/.tmux.conf" "$HOME/.tmux.conf"
for f in 01-aliases 02-keys 10-layer 13-splits; do
    ln -s "$repo/tmux/rc.d/$f.conf" "$HOME/.config/rc/tmux/"
done
outer() { tmux -L outer -f /dev/null "$@"; }
trap 'outer kill-server 2>/dev/null || true
      tmux kill-server 2>/dev/null || true; rm -rf "$tmp"' EXIT

# Panes as wide as the window, and panes as high.
stand() {
    local wide='#{==:#{pane_width},#{window_width}}'
    local high='#{==:#{pane_height},#{window_height}}'
    tmux list-panes -t s: -F "$wide $high" |
        awk '{ w += $1; h += $2 } END { print w "," h }'
}

# keys <what> <want> <key>...: from the layer, and waits for the outcome.
keys() {
    local what="$1" want="$2" got= key
    shift 2
    tmux switch-client -c "$client" -T plugins
    # Apart, or assume-paste-time takes them for a paste.
    for key in "$@"; do
        outer send-keys "$key"
        sleep 0.1
    done
    for _ in $(seq 30); do
        got="$(stand)"
        [ "$got" = "$want" ] && break
        sleep 0.1
    done
    if [ "$got" = "$want" ]; then
        echo "ok   $what"
    else
        echo "FAIL $what: want $want, got $got"
        fails=$((fails + 1))
    fi
}

tmux new -d -s s 'sleep 600' \; split-window -v 'sleep 600' \; \
    split-window -v 'sleep 600'
outer new -d -x 120 -y 40 "env -u TMUX tmux attach -t s"
for _ in $(seq 50); do
    [ -n "$(tmux list-clients)" ] && break
    sleep 0.1
done
client="$(tmux list-clients -F '#{client_name}')"

keys "s V puts stacked panes side by side" 0,3 s V
keys "s V again changes nothing" 0,3 s V
keys "s H stacks them" 3,0 s H
keys "s V and back" 0,3 s V

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
