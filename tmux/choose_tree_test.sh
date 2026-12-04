#!/usr/bin/env bash
# Renders the session chooser (@choose-tree-format in rc.d/02-keys.conf) on a
# throwaway server and checks the window counts line up. Tree mode draws only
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
outer new -d -x 100 -y 20 "env -u TMUX tmux attach -t rc"
for _ in $(seq 50); do
    [ -n "$(tmux list-clients)" ] && break
    sleep 0.1
done

tmux sessions -t rc
rows=""
for _ in $(seq 50); do
    rows="$(outer capture-pane -p | grep ' windows' || true)"
    [ "$(printf '%s\n' "$rows" | grep -c .)" -eq 3 ] && break
    sleep 0.1
done
column() {
    printf '%s\n' "$rows" | grep -- "$1" |
        awk '{ print index($0, " windows") }'
}

want="$(column '+ rc:')"
check "11 windows lines up with 1" "$want" "$(column '+ cosmos/main:')"
check "long name lines up" "$want" "$(column monitoring)"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
