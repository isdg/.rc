#!/usr/bin/env bash
# Types Ctrl and Alt letters as Ghostty sends them on a Russian layout into
# a real client on a throwaway server, and checks what the pane reads and
# which bindings answer after russian.sh.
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
export TMUX_TMPDIR="$tmp"
LC_ALL="$(locale -a | grep -i -E '^(en_US|C)\.utf-?8$' | sed -n 1p)"
export LC_ALL
cat > "$tmp/conf" <<'EOF'
set -s extended-keys on
set -s extended-keys-format csi-u
bind -n C-c set -g @root yes
bind C-l set -g @prefix yes
bind -T plugins 'C-;' set -g @mark yes
bind -n C-t switch-client -T plugins
bind -T splits x display ""
bind -T moves x display ""
EOF
outer() { tmux -L outer -f /dev/null "$@"; }
trap 'outer kill-server 2>/dev/null || true
      tmux kill-server 2>/dev/null || true; rm -rf "$tmp"' EXIT

# type <text>: the bytes, as the terminal would send them.
type() {
    # shellcheck disable=SC2046
    outer send-keys -H $(printf '%b' "$1" | od -An -v -tx1)
}

# reads <text>: types it, and prints what the pane got, in hex.
reads() {
    : > "$tmp/got"
    type "$1"
    for _ in $(seq 50); do
        [ -s "$tmp/got" ] && break
        sleep 0.1
    done
    sleep 0.1
    od -An -v -tx1 "$tmp/got" | tr -d ' \n'
}

tmux -f "$tmp/conf" new -d -x 80 -y 24 \
    "stty raw -echo; exec cat -u >> '$tmp/got'"
sh "$repo/tmux/russian.sh"
sh "$repo/tmux/russian.sh"
outer new -d -x 80 -y 24 "env -u TMUX tmux attach"
for _ in $(seq 50); do
    [ -n "$(tmux list-clients)" ] && break
    sleep 0.1
done
sleep 0.3

check "Ctrl-ф is Ctrl-a" 01 "$(reads '\033[27;5;1092~')"
check "Alt-и is Alt-b" 1b62 "$(reads '\033[27;3;1080~')"
check "Alt-и as Esc and a letter too" 1b62 "$(reads '\033и')"
check "Alt-Shift-И is Alt-B" 1b42 "$(reads '\033[27;4;1048~')"
check "Alt-ю is Alt-." 1b2e "$(reads '\033[27;3;1102~')"
check "Ctrl-х is Ctrl-[" 1b "$(reads '\033[27;5;1093~')"
check "Ctrl-Ф is Ctrl-A" 01 "$(reads '\033[27;5;1060~')"
check "Alt-ж is Alt-;" 1b3b "$(reads '\033[27;3;1078~')"
check "Alt-э is Alt-'" 1b27 "$(reads '\033[27;3;1101~')"
check "Alt-Э is Alt-\"" 1b22 "$(reads '\033[27;4;1069~')"
check "Alt-Х is Alt-{" 1b7b "$(reads '\033[27;4;1061~')"
check "Alt-Ю is Alt->" 1b3e "$(reads '\033[27;4;1070~')"
check "Ctrl-ж is Ctrl-;" "$(reads '\033[27;5;59~')" \
    "$(reads '\033[27;5;1078~')"
check "bare marks are typed" d0b6d18ed185 "$(reads 'жюх')"
check "Ctrl-a stays" 01 "$(reads '\033[27;5;97~')"
check "a bare ф is typed" d184 "$(reads 'ф')"

type '\033[27;5;1089~'
type '\002\033[27;5;1076~'
type '\024\033[27;5;1078~'
sleep 0.3
check "a root binding answers on Ctrl-с" yes "$(tmux show -gv @root)"
check "a prefix one on Ctrl-д" yes "$(tmux show -gv @prefix)"
check "a quoted one on Ctrl-ж" yes "$(tmux show -gv @mark)"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
