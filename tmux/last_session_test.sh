#!/usr/bin/env bash
# Types prefix x and & (rc.d/02-keys.conf) into a real client on a throwaway
# server: they ask before ending the last session, and only then.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
fails=0

unset TMUX
export HOME="$tmp/home" TMUX_TMPDIR="$tmp"
mkdir -p "$HOME/.config/rc/tmux"
ln -s "$repo/tmux/.tmux.conf" "$HOME/.tmux.conf"
for f in 00-options 01-aliases 02-keys 99-russian; do
    ln -s "$repo/tmux/rc.d/$f.conf" "$HOME/.config/rc/tmux/"
done
outer() { tmux -L outer -f /dev/null "$@"; }
trap 'outer kill-server 2>/dev/null || true
      tmux kill-server 2>/dev/null || true; rm -rf "$tmp"' EXIT

# Sessions, windows and panes left on the server; "gone" once it exits.
left() {
    tmux list-panes -a -F '#{session_name} #{window_id}' 2>/dev/null |
        awk '{ s[$1]; w[$2] }
             END { print NR ? length(s) "," length(w) "," NR : "gone" }' ||
        true
}

asks() { outer capture-pane -p | grep -q 'kill last session s?'; }

wait_for() {
    for _ in $(seq 30); do
        "$@" && return
        sleep 0.1
    done
    return 1
}

is_left() { [ "$(left)" = "$1" ]; }

report() {
    if [ "$2" = "$3" ]; then
        echo "ok   $1"
    else
        echo "FAIL $1: want $2, got $3"
        fails=$((fails + 1))
    fi
}

# start <tmux command>...: a server with session s and what the command adds.
start() {
    tmux kill-server 2>/dev/null || true
    outer kill-server 2>/dev/null || true
    wait_for is_left gone
    tmux new -d -s s 'sleep 600' \; "$@"
    outer new -d -x 120 -y 40 "env -u TMUX tmux attach -t s"
    wait_for eval '[ -n "$(tmux list-clients)" ]'
    client="$(tmux list-clients -F '#{client_name}')"
}

press() {
    tmux switch-client -c "$client" -T prefix
    outer send-keys "$1"
}

# silent <what> <key> <left>
silent() {
    press "$2"
    wait_for is_left "$3" || true
    report "$1" "$3" "$(left)"
}

# asking <what> <key>: n keeps the session, y ends it.
asking() {
    press "$2"
    wait_for asks && got=asks || got=silent
    report "$1 asks" asks "$got"
    [ "$got" = asks ] || return 0
    outer send-keys n
    sleep 0.3
    report "$1, n keeps it" 1,1,1 "$(left)"
    press "$2"
    wait_for asks || true
    outer send-keys y
    wait_for is_left gone || true
    report "$1, y ends it" gone "$(left)"
}

start set -g status on
asking "x on the last pane" x
start set -g status on
asking "& on the last window" '&'
start set -g status on
asking "the Russian x on the last pane" ч
start move-window -t 5
asking "& on a last window not at index 1" '&'

start split-window 'sleep 600'
silent "x with another pane" x 1,1,1
start new-window -d 'sleep 600'
silent "x with another window" x 1,1,1
start new-window -d 'sleep 600'
silent "& with another window" '&' 1,1,1
start new-session -d -s t 'sleep 600'
silent "x with another session" x 1,1,1
start new-session -d -s t 'sleep 600'
silent "& with another session" '&' 1,1,1

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
