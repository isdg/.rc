#!/usr/bin/env bash
# Types ahead of the two-line prompt's redraw, on a throwaway tmux server,
# and checks that the output above the prompt keeps every line.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(cd "$(mktemp -d)" && pwd -P)"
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

unset TMUX TMUX_PANE
export TMUX_TMPDIR="$tmp"
t() { tmux -L redraw -f /dev/null "$@"; }
trap 't kill-server 2>/dev/null || true; rm -rf "$tmp"' EXIT

mkdir "$tmp/bin" "$tmp/dir"
printf '#!/bin/sh\nexit 130\n' > "$tmp/bin/fzf"
chmod +x "$tmp/bin/fzf"
cat > "$tmp/.zshrc" <<RC
PATH="$tmp/bin:\$PATH"
source "$repo/zsh/rc.d/16-fzf.zsh"
source "$repo/zsh/rc.d/17-vimode.zsh"
PROMPT=\$'top\n> '
printf 'line%d\n' {1..20}
RC

# await <pattern>: until the screen's last line matches it.
await() {
    for _ in $(seq 100); do
        t capture-pane -p -t x | sed '/^$/d' | tail -1 | grep -q "$1" &&
            return
        sleep 0.05
    done
    echo "timeout: $1"
}

# survivors <keys>...: the output lines left once the keys, sent as one
# write, are handled; `done` typed after them shows that they are.
survivors() {
    t new-session -d -s x -x 80 -y 40 -c "$tmp/dir" \
        "env HOME='$tmp' ZDOTDIR='$tmp' zsh -i"
    await '^>'
    t send-keys -t x "$@"
    sleep 0.5
    t send-keys -t x -l 'done'
    await 'done$'
    t capture-pane -p -t x | grep -c '^line' || true
    t kill-session -t x
}

check "Esc i, repeated" 20 "$(survivors Escape i Escape i Escape i)"
check "<Space>gd outside a repo, then i" 20 \
    "$(survivors Escape Space g d i)"
check "<Space>b cancelled, then i" 20 "$(survivors Escape Space b i)"
check "<Space>gd twice, then i" 20 \
    "$(survivors Escape Space g d Space g d i)"
check "<Space>b twice, then i" 20 \
    "$(survivors Escape Space b Space b i)"
check "<Space>J cancelled, then i" 20 "$(survivors Escape Space J i)"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
