#!/usr/bin/env bash
# Exercises resume.sh on a throwaway tmux server, wired in through
# tmux/rc.d/07-plugins.conf. A copy of bash named claude stands in for
# Claude Code, so the hook sees a claude process above it.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
hook="$repo/claude/hooks/resume.sh"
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
mkdir -p "$HOME/.config/rc/tmux" "$tmp/res"
ln -s "$repo/tmux/.tmux.conf" "$HOME/.tmux.conf"
ln -s "$repo/tmux/rc.d/07-plugins.conf" "$HOME/.config/rc/tmux/"
trap 'tmux -L rt kill-server 2>/dev/null || :; rm -rf "$tmp"' EXIT

cp "$(command -v bash)" "$tmp/claude"
cat > "$tmp/tag.sh" <<EOF
printf '{"session_id":"%s"}' "\$1" | bash "$hook" "\${2:-tag}"
EOF

rt() { tmux -L rt "$@"; }
opt() { rt display -p -t "$1" '#{@claude_session}'; }
wait_tag() {
    for _ in $(seq 50); do
        [ -n "$(opt "$1")" ] && break
        sleep 0.1
    done
}

# fg.sh runs its command as a foreground job, as an interactive shell does.
# Pane 0: claude a shell deep, like zsh started from the pane's zsh. Pane 1:
# a claude started by that claude. Pane 2: no claude at all.
printf 'set -m\n"$@"\n' > "$tmp/fg.sh"
rt new -d -s main "sh $tmp/fg.sh $tmp/claude $tmp/tag.sh aaaa-1; sleep 600"
rt split-window -t main "sh $tmp/fg.sh $tmp/claude -c \
    '$tmp/claude $tmp/tag.sh bbbb-2; touch $tmp/p1; sleep 600'"
rt split-window -t main \
    "sh -c 'sh $tmp/tag.sh cccc-3; touch $tmp/p2; sleep 600'"
wait_tag main:0.0
for _ in $(seq 50); do
    [ -e "$tmp/p1" ] && [ -e "$tmp/p2" ] && break
    sleep 0.1
done
check "the pane's claude tags it" aaaa-1 "$(opt main:0.0)"
check "a nested claude does not" "" "$(opt main:0.1)"
check "no claude, no tag" "" "$(opt main:0.2)"

export TMUX="$(rt display -p '#{socket_path}'),0,0"
in_pane() { TMUX_PANE="$(rt display -p -t main:0.0 '#{pane_id}')" "$@"; }
in_pane "$tmp/claude" "$tmp/tag.sh" zzzz-9 untag
check "untag leaves another session's tag" aaaa-1 "$(opt main:0.0)"
in_pane "$tmp/claude" "$tmp/tag.sh" aaaa-1 untag
check "untag clears its own tag" "" "$(opt main:0.0)"
rt set -p -t main:0.0 @claude_session aaaa-1

rt set -g @resurrect-dir "$tmp/res"
eval "$(rt show -gv @resurrect-hook-post-save-layout) \"$tmp/res/save.txt\""
check "save adds one line per tagged pane" \
    "$(printf 'claude_session\tmain\t0\t0\taaaa-1')" \
    "$(cat "$tmp/res/save.txt")"

rt new -d -s back sh \; split-window -t back "sleep 600"
{
    printf 'pane\tback\t0\n'
    printf 'claude_session\tback\t0\t0\tdddd-4\n'
    printf 'claude_session\tback\t0\t1\teeee-5\n'
    printf 'claude_session\tback\t0\t0\tx; rm -rf ~\n'
    printf 'claude_session\tgone\t0\t0\tffff-6\n'
} > "$tmp/res/save.txt"
ln -s save.txt "$tmp/res/last"
sleep 0.3
status=0
eval "$(rt show -gv @resurrect-hook-post-restore-all)" || status=$?
check "restore succeeds" 0 "$status"
sleep 0.3
screen() { rt capture-pane -p -t "$1" | grep -o 'claude --resume.*' || :; }
check "restore types the resume into a shell" \
    "claude --resume dddd-4" "$(screen back:0.0)"
check "restore leaves a running program alone" "" "$(screen back:0.1)"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
