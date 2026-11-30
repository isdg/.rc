#!/usr/bin/env bash
# Runs nf from rc.d/15-aliases.zsh in a headless nvim on the real config, its
# fzf driven by a `load` bind: a pick must open the file, a cancel must quit
# nvim with fzf's status.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/proj/sub"
echo alpha > "$tmp/proj/a.txt"
echo beta > "$tmp/proj/sub/b.txt"

# $1: fzf options standing in for the keys. Prints nf's status, then the
# file nvim opened, if any.
nf_with() {
    rm -f "$tmp/opened"
    FZF_DEFAULT_OPTS="$1" zsh -f -c '
        source "$1/zsh/rc.d/15-aliases.zsh"
        tmp=$2
        nvim() {
            command nvim --headless \
                -c "let g:fzf_history_dir = \"$tmp/history\"" \
                -c "au BufRead * call writefile([@%], \"$tmp/opened\")" \
                -c "au BufRead * call timer_start(0, {-> execute(\"qa!\")})" \
                "$@"
        }
        cd "$tmp/proj" && nf
    ' _ "$repo" "$tmp" >/dev/null 2>&1 &
    local pid=$! i status=0
    for i in $(seq 100); do
        kill -0 "$pid" 2>/dev/null || break
        sleep 0.1
    done
    if kill -0 "$pid" 2>/dev/null; then
        pkill -P "$pid" || true
        kill "$pid" || true
        echo "timeout"
        return
    fi
    wait "$pid" || status=$?
    echo "$status $(cat "$tmp/opened" 2>/dev/null)"
}

fail=0
check() {
    if [[ $2 == "$3" ]]; then
        echo "ok   $1"
    else
        echo "FAIL $1: got '$2', want '$3'"
        fail=1
    fi
}

check "a pick opens the file" \
    "$(nf_with '--query=b.txt --bind=load:accept')" "0 $tmp/proj/sub/b.txt"
check "a cancel quits with fzf's status" \
    "$(nf_with '--bind=load:abort')" "130 "
exit "$fail"
