#!/usr/bin/env bash
# Exercises sources.py against a throwaway home, rcstate and transcripts.
set -euo pipefail

src="$(readlink -f "$(dirname "${BASH_SOURCE[0]}")/sources.py")"
tmp="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
fails=0

check() {
    local what="$1"; shift
    if "$@"; then
        echo "ok   $what"
    else
        echo "FAIL $what"
        fails=$((fails + 1))
    fi
}

export HOME="$tmp/home" PALACE_DIR="$tmp/home/vault"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
unset CODEX_HOME
live="$HOME/.claude"
one="$HOME/.rcstate/mac-one"
two="$HOME/.rcstate/mac-two"
mkdir -p "$live/projects/app" "$HOME/.codex/sessions/2026" "$HOME/app/web" \
    "$HOME/plain/sub" "$HOME/vault" "$HOME/palace" \
    "$one"/{claude,codex/conversations/app} "$two/claude"
git -C "$HOME/app" init -q
git -C "$HOME/app" -c user.name=t -c user.email=t@t commit -q \
    --allow-empty -m init
git -C "$HOME/app" worktree add -q "$HOME/app-oda"

# prompt <second> <session> <folder> <text>, on 2026-12-01 at 10:00 UTC
prompt() {
    jq -cn --argjson at "$1" --arg s "$2" --arg p "$HOME/$3" --arg t "$4" \
        '{display: $t, pastedContents: {}, project: $p, sessionId: $s,
          timestamp: ((1796119200 + $at) * 1000)}'
}
# entry <second> <session> <content json> <more json>
entry() {
    jq -cn --argjson at "$1" --arg s "$2" --arg cwd "$HOME/app" \
        --argjson content "$3" --argjson more "$4" \
        '{type: "user", sessionId: $s, cwd: $cwd,
          timestamp: (1796119200 + $at | todate),
          message: {$content}} + $more'
}
words() { "$src" said "$@" | cut -d ' ' -f 4-; }
is() {
    local want="$1"; shift
    diff <(printf '%s' "$want") <("$@")
}
human='{"origin": {"kind": "human"}}'

prompt 0 s1 app "shared by both" | tee "$one/claude/history.jsonl" \
    > "$two/claude/history.jsonl"
prompt 10 s2 app/web "from a subfolder" >> "$two/claude/history.jsonl"
{
    prompt 0 s1 app "shared by both"
    prompt 20 s3 app-oda "from a worktree"
    prompt 30 s3 app "/theme"
    prompt 31 s3 app "/grill with args"
    prompt 40 s4 app "typed early"
    prompt 50 s5 app "resumed"
    prompt 60 s6 plain/sub "outside git"
    prompt 70 s7 old/web "folder is gone"
    prompt 80 s8 vault "secret one"
    prompt 81 s8 palace/deep "secret two"
    prompt 90 s9 app "look [Pasted text #1 +9 lines]"
} > "$live/history.jsonl"

command='"<command-name>/grill\n<command-args>with args</command-args>"'
rejection="the user said:\nuse a PR\n\nNote: The user's next message may"
result() {
    jq -cn --arg text "$(printf '%b' "$1")" \
        '[{type: "tool_result", is_error: true, content: $text}]'
}
{
    entry 31 s3 "$command" '{}'
    entry 4000 s4 '"typed early"' "$human"
    entry 51 s55 '"resumed"' "$human"
    entry 92 s9 '"look <pasted_content id=1>all of it</pasted_content id=1>"' \
        "$human"
    entry 100 s9 '"noise"' '{}'
    entry 100 s9 '"noise"' '{"isMeta": true, "origin": {"kind": "human"}}'
    entry 100 s9 '"noise"' '{"origin": {"kind": "task-notification"}}'
    entry 100 s9 '"noise"' '{"type": "assistant"}'
    entry 100 s9 '[{"type": "tool_result", "content": "noise"}]' '{}'
    entry 110 s9 "$(result "$rejection")" \
        "{\"toolUseResult\": \"Error: The user doesn't want to proceed\"}"
    entry 111 s9 "$(result 'the user said: noise')" \
        '{"toolUseResult": "Error: x"}'
    entry 120 s9 "$(result noise)" '{"toolUseResult": {
        "answers": {"Which?": "B"},
        "annotations": {"Which?": {"notes": "for now"}}}}'
    entry 130 s9 null '{"type": "attachment", "attachment": {
        "type": "queued_command", "commandMode": "prompt",
        "origin": {"kind": "human"}, "prompt": "mid-turn"}}'
    echo null
    echo '{"truncated'
} > "$live/projects/app/s9.jsonl"

{
    echo "  session     : t1"
    echo "  cwd         : $HOME/app"
    echo "─── user"
} > "$one/codex/conversations/app/t1.txt"
echo '{"session_id": "t1", "ts": 1796119340, "text": "told codex"}' \
    > "$one/codex/history.jsonl"
jq -cn --arg cwd "$HOME/app" '{payload: {id: "t2", $cwd}}' \
    > "$HOME/.codex/sessions/2026/rollout-t2.jsonl"
echo '{"session_id": "t2", "ts": 1796119350, "text": "codex, live"}' \
    > "$HOME/.codex/history.jsonl"

all='shared by both
from a subfolder
from a worktree
with args
typed early
resumed
look <pasted_content id=1>all of it</pasted_content id=1>
[rejected] use a PR
[answered] B [asked] Which? [note] for now
mid-turn
told codex
codex, live
'
check "a project's words come once each, from every source" \
    is "$all" words "$HOME/app"
check "a worktree names the same project" is "$all" words "$HOME/app-oda"
check "a folder outside git is a project" \
    is $'outside git\n' words "$HOME/plain"
check "a folder that is gone is a project" \
    is $'folder is gone\n' words "$HOME/old"
check "the vault is refused" \
    is "" bash -c '! "$0" said "$1" 2>/dev/null' "$src" "$HOME/vault"
check "and so is a folder below the default one" \
    is "" bash -c '! "$0" said "$1" 2>/dev/null' "$src" "$HOME/palace/deep"
check "--since drops what is older" \
    is $'told codex\ncodex, live\n' \
    words "$HOME/app" --since 2026-12-01T10:02:15Z
check "a cut is marked" \
    is $'share [cut]\n' bash -c \
    '"$0" said "$1" --width 5 | head -n 1 | cut -d " " -f 4-' "$src" "$HOME/app"

store="$tmp/store"
mkdir "$store"
"$src" said "$HOME/app" --marks "$tmp/marks" > /dev/null
jq '{read: {normal: .read}, folders}' "$tmp/marks" > "$store/.dream.json"
check "a second dream has nothing to read" \
    is "" words "$HOME/app" --store "$store"
check "the other depth still has everything" \
    is "$all" words "$HOME/app" --store "$store" --depth deep
prompt 5 s0 app "late from the other mac" >> "$two/claude/history.jsonl"
check "what another machine syncs before its mark stays read" \
    is "" words "$HOME/app" --store "$store"
prompt 11 s0 app "even later" >> "$two/claude/history.jsonl"
check "what it syncs after its own mark is still read" \
    is $'even later\n' words "$HOME/app" --store "$store"
check "a project not dreamed before is read from its start" \
    is $'folder is gone\n' words "$HOME/old" --store "$store"

slug() { printf '%s' "$HOME/$1" | tr -c 'A-Za-z0-9' -; }
note() { mkdir -p "$1" && echo x > "$1/MEMORY.md"; }
for folder in app app-oda old vault unheard; do
    note "$live/projects/$(slug "$folder")/memory"
done
note "$two/claude/memory/$(slug plain)"
note "$two/claude/memory/$(slug app)"
note "$two/claude/memory/$(slug vault)"
"$src" list > "$tmp/list"
row() { grep -A 4 -x -- "$HOME/$1" "$tmp/list"; }
check "list marks the store sessions load" \
    grep -q " store: .*$(slug app)/memory" <(row app)
check "and a worktree's own store as left behind" \
    grep -q "left behind: .*$(slug app-oda)/memory" <(row app)
check "a folder that is gone is marked, with its store" \
    grep -q "left behind: .*$(slug old)/memory" <(row "old  GONE")
check "a store only rcstate has is left behind" \
    grep -q "left behind: $two" <(row plain)
check "a live store hides rcstate's copy of it" \
    test "$(grep -c -- "$(slug app)/memory" "$tmp/list")" = 1
check "a store no session explains is unknown" \
    grep -q "^unknown project.*$(slug unheard)" "$tmp/list"
check "list never names the vault" \
    test "$(grep -c -e vault -e palace "$tmp/list")" = 0

plan() { mkdir -p "$1/plans" && echo x > "$1/plans/$2.md"; }
plan "$live" fresh
plan "$live" private
plan "$live" mentioned
plan "$one/claude" expired
wrote() {
    jq -cn --arg cwd "$HOME/$1" --arg f "$HOME/.claude/plans/$2.md" \
        '{type: "assistant", $cwd, message: {content: [
          {type: "tool_use", name: "Write", input: {file_path: $f}}]}}'
}
wrote app fresh >> "$live/projects/app/s9.jsonl"
entry 140 s9 '"see plans/mentioned.md"' "$human" \
    >> "$live/projects/app/s9.jsonl"
mkdir -p "$live/projects/$(slug vault)" "$one/claude/conversations/app"
wrote vault private > "$live/projects/$(slug vault)/v.jsonl"
{
    echo "  cwd         : $HOME/app"
    echo "─── assistant"
    echo "  [Write] $HOME/.claude/plans/expired.md"
} > "$one/claude/conversations/app/old.txt"
check "plans are the ones a project's sessions wrote" \
    is "$one/claude/plans/expired.md"$'\n'"$live/plans/fresh.md"$'\n' \
    "$src" plans "$HOME/app"
sed -i.bak '/plans\//d' "$live/projects/app/s9.jsonl"

mv "$HOME/.rcstate" "$tmp/away"
check "without rcstate the live logs serve" \
    is "$(grep -v -e subfolder -e 'told codex' <<< "$all")"$'\n' \
    bash -c '"$0" said "$1" | cut -d " " -f 4-' "$src" "$HOME/app"
mv "$tmp/away" "$HOME/.rcstate"

[ "$fails" -eq 0 ] || { echo "$fails failed"; exit 1; }
