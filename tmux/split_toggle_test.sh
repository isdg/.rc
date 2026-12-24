#!/usr/bin/env bash
# Runs split_toggle.sh on a throwaway server: the last window comes in as a
# split and goes back out with its place, its name and the focus kept.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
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

# One window per word, panes by title in order, * on the focused one.
layout() {
    tmux list-windows -t s -F '#{window_id}' | while read -r w; do
        tmux list-panes -t "$w" -F \
            '#{pane_title}#{?#{&&:#{window_active},#{pane_active}},*,}' |
            paste -sd+ -
    done | paste -sd' ' -
}
names() { tmux list-windows -t s -F '#{window_name}' | paste -sd, -; }
toggle() {
    local pane
    pane="$(tmux display -p -t s: '#{pane_id}')"
    sh "$repo/tmux/split_toggle.sh" "$client" "$pane"
}

tmux new -d -s s -n 'a #S' 'sleep 600'
outer new -d -x 160 -y 30 "env -u TMUX tmux attach -t s"
for _ in $(seq 50); do
    [ -n "$(tmux list-clients)" ] && break
    sleep 0.1
done
client="$(tmux list-clients -F '#{client_name}')"
tmux select-pane -t s: -T A
toggle
check "one window has nothing to split in" "A*" "$(layout)"

tmux neww -a -t s: -n 'b two' 'sleep 600' \; select-pane -T B \; \
    neww -a -t s: -n c 'sleep 600' \; select-pane -T C \; \
    select-window -t '{end}' \; select-window -t ':-' \; \
    select-window -t ':-'
before="$(names)"
check "three windows" "A* B C" "$(layout)"

toggle
check "the last window comes in on the right" "A*+B C" "$(layout)"
check "side by side" 1 "$(tmux display -p -t s: \
    '#{?#{==:#{pane_height},#{window_height}},1,0}')"
toggle
check "and goes back out" "A* B C" "$(layout)"
check "with its name" "$before" "$(names)"

toggle
tmux select-pane -t s:.{right}
toggle
check "it leaves with the focus on it" "A B* C" "$(layout)"
check "names kept" "$before" "$(names)"
toggle
check "from the right one, the left comes in left" "A+B* C" "$(layout)"
tmux select-pane -t s:.{left}
toggle
check "and goes back left" "A* B C" "$(layout)"
check "names kept again" "$before" "$(names)"

tmux set -w -t s:{next} automatic-rename on
toggle
toggle
check "an automatic name stays automatic" 1 \
    "$(tmux display -p -t s:{next} '#{automatic-rename}')"

tmux split-window -h -t s: 'sleep 600' \; select-pane -T D
toggle
check "a pane you split goes out too" "A D* B C" "$(layout)"

# Marks that outlive their pair: windows a, b and c again, b pulled into a.
pair() {
    local w
    w="$(tmux list-windows -t s -F '#{window_id}')"
    tmux neww -a -t s:{end} -n a 'sleep 600' \; select-pane -T A \; \
        neww -a -t s: -n b 'sleep 600' \; select-pane -T B \; \
        neww -a -t s: -n c 'sleep 600' \; select-pane -T C
    for w in $w; do tmux kill-window -t "$w"; done
    tmux select-window -t s:b \; select-window -t s:a
    toggle
}

pair
tmux select-pane -t s:.{right} \; break-pane -a \; \
    split-window -h 'sleep 600' \; select-pane -T D
window="$(tmux display -p -t s: '#{window_id}')"
toggle
check "your own split of a pane once pulled" "A B D* C" "$(layout)"
check "the focused one left, not it" B \
    "$(tmux display -p -t "$window" '#{pane_title}')"

pair
tmux kill-pane -t s:.{left}
tmux select-window -t s:c \; select-window -t s:a
toggle
check "a pane whose host is gone pulls the next" "B*+C" "$(layout)"
toggle
check "and puts it back" "B* C" "$(layout)"
check "names in place" "a,c" "$(names)"

pair
tmux select-pane -t s:.{right} \; break-pane -a -n b
toggle
toggle
check "a pane once pulled pulls its host and back" "A B* C" "$(layout)"
tmux select-window -t s:b
toggle
tmux select-pane -t s:.{left}
toggle
check "whichever has the focus" "A* B C" "$(layout)"
check "every name kept" "a,b,c" "$(names)"

tmux select-window -t s:c \; select-window -t s:a
tmux switch-client -c "$client" -T moves
outer send-keys p
for _ in $(seq 50); do
    [ "$(layout)" = "A*+C B" ] && break
    sleep 0.1
done
check "p p runs it" "A*+C B" "$(layout)"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
