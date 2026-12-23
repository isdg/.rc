#!/usr/bin/env bash
# Exercises the server picker (rc.d/17-servers.conf, servers.sh) on throwaway
# servers. The client that moves must be a real terminal client, so an outer
# server hosts it in a pane.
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
ln -s "$repo/tmux/rc.d/17-servers.conf" "$HOME/.config/rc/tmux/"
servers=(a b "it's" outer)
trap 'for s in "${servers[@]}"; do tmux -L "$s" kill-server 2>/dev/null || :
      done; rm -rf "$tmp"' EXIT

tmux -L a new -d -s one
tmux -L b new -d -s two \; new -d -s three
tmux -L "it's" new -d -s four "echo hi-four; sleep 600"
# A server killed by a signal leaves its socket behind.
tmux -L dead -f /dev/null new -d
kill -9 "$(tmux -L dead display -p '#{pid}')"
sleep 0.2

servers_sh() { sh "$repo/tmux/servers.sh" "$@"; }
check "list skips the dead socket" \
    "a 1 sessions 0 clients|b 2 sessions 0 clients|it's 1 sessions 0 clients" \
    "$(servers_sh list | tr '\t' ' ' | paste -sd '|' -)"

tmux -L outer -f /dev/null new -d -x 100 -y 30 "env -u TMUX tmux -L a attach"
# The server the client of "$1" is on, once it has one.
on() {
    local s
    for _ in $(seq 50); do
        for s in a b "it's"; do
            if [ -n "$(tmux -L "$s" list-clients 2>/dev/null)" ]; then
                echo "$s"
                return
            fi
        done
        sleep 0.1
    done
    echo none
}
# Waits for the client to leave server "$1", then says where it is.
moved() {
    for _ in $(seq 50); do
        [ -z "$(tmux -L "$1" list-clients 2>/dev/null)" ] && break
        sleep 0.1
    done
    on
}
client() { tmux -L "$1" list-clients -F '#{client_name}'; }

check "the client starts on a" a "$(on)"
check "preview shows the newest session's pane" hi-four \
    "$(servers_sh preview "it's" | grep -o hi-four)"
first="$(servers_sh preview b | awk 'NR == 1 { print $1 }')"
servers_sh move "$(client a)" "$tmp/tmux-$(id -u)/a" b
check "move takes the client to b" b "$(moved a)"
check "move lands on the session preview leads with" "$first" \
    "$(tmux -L b list-clients -F '#{client_session}')"
servers_sh move "$(client b)" "$tmp/tmux-$(id -u)/b" "it's"
check "move survives a quote in the name" "it's" "$(moved b)"

# Types "$1" into the picker's fzf once it is up, and takes the one match.
take() {
    for _ in $(seq 50); do
        tmux -L outer capture-pane -p | grep -q 'server >' && break
        sleep 0.1
    done
    tmux -L outer send-keys -l "^$1"
    # fzf reads its list after drawing the prompt: wait until one row matches.
    for _ in $(seq 50); do
        tmux -L outer capture-pane -p | grep -q ' 1/[0-9]' && break
        sleep 0.1
    done
    tmux -L outer send-keys Enter
}

tmux -L outer send-keys C-b C-s
take a
check "prefix C-s picks a server" a "$(moved "it's")"

# The move hangs up the popup; pick must not pass that on as a failure.
servers_sh pick "$(client a)" "$tmp/tmux-$(id -u)/a" &
pick=$!
take b
status=0
wait "$pick" || status=$?
check "pick moves the client" b "$(moved a)"
check "pick succeeds after the move" 0 "$status"

tmux -L outer send-keys C-b C-l
check "prefix C-l goes back to the last server" a "$(moved b)"
tmux -L outer send-keys C-b C-l
check "prefix C-l again returns" b "$(moved a)"

# A second terminal comes to b from elsewhere; the first still goes to a.
tmux -L outer new-window -d "env -u TMUX tmux -L \"it's\" attach"
first="$(client b)"
on_quote() {
    for _ in $(seq 50); do
        [ -n "$(client "it's")" ] && break
        sleep 0.1
    done
    client "it's"
}
second="$(on_quote)"
servers_sh move "$second" "$tmp/tmux-$(id -u)/it's" b
for _ in $(seq 50); do
    [ "$(client b | wc -l)" -eq 2 ] && break
    sleep 0.1
done
servers_sh last "$first" "$tmp/tmux-$(id -u)/b"
for _ in $(seq 50); do
    [ -n "$(client a)" ] && break
    sleep 0.1
done
check "each terminal has its own last server" "$first" "$(client a)"
servers_sh last "$second" "$tmp/tmux-$(id -u)/b"
check "a quote in the last server's name" "$second" "$(on_quote)"

tmux -L b kill-server
tmux -L outer send-keys C-b C-l
take "it's"
check "the last server gone: the picker opens" "it's" "$(moved a)"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
