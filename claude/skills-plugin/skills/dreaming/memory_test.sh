#!/usr/bin/env bash
# Exercises memory.py against throwaway stores and transcripts.
set -euo pipefail

mem="$(readlink -f "$(dirname "${BASH_SOURCE[0]}")/memory.py")"
tmp="$(mktemp -d)"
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
fails_with() {
    local want="$1" out; shift
    ! out="$("$@" 2>&1)" && grep -qF -- "$want" <<< "$out"
}

store="$tmp/proj/memory"
mkdir -p "$store"
echo a > "$store/a.md"
echo b > "$store/b.md"
printf -- '- [A](a.md) — a\n- [B](./b.md) — b\n' > "$store/MEMORY.md"
check "a sound store passes" "$mem" check "$store"

echo c > "$store/c.md"
check "an unreachable note is reported" \
    fails_with "unreachable: c.md" "$mem" check "$store"
echo 'see [[c]]' > "$store/b.md"
check "a note linked from an indexed one is reachable" \
    "$mem" check "$store"
printf -- '---\nname: see-c\n---\nc\n' > "$store/c.md"
echo 'see [[see-c]]' > "$store/b.md"
check "a note linked by its name is reachable" "$mem" check "$store"
printf -- '- [C](c.md) — c\n- [D](d.md) — d\n' >> "$store/MEMORY.md"
check "a dead link is reported" \
    fails_with "dead link: d.md" "$mem" check "$store"
sed '$d' "$store/MEMORY.md" > "$tmp/index"
cp "$tmp/index" "$store/MEMORY.md"
printf 'x\0y\n' > "$store/c.md"
check "a NUL byte is reported" \
    fails_with "NUL byte: c.md" "$mem" check "$store"
echo c > "$store/c.md"
for _ in $(seq 160); do echo "- x" >> "$store/MEMORY.md"; done
check "an index near its limit is reported" \
    fails_with "index size: 163 of 200 lines" "$mem" check "$store"
cp "$tmp/index" "$store/MEMORY.md"

"$mem" stage "$store" "$tmp/work"
check "stage copies the store twice" \
    diff -r "$tmp/work/old" "$tmp/work/new"
check "stage never reuses a work directory" \
    fails_with "exists" "$mem" stage "$store" "$tmp/work"
check "stage refuses to work inside the store" \
    fails_with "outside" "$mem" stage "$store" "$store/work"

rm "$tmp/work/new/c.md"
check "apply refuses a broken new store" \
    fails_with "dead link: c.md" "$mem" apply "$store" "$tmp/work"
sed '$d' "$tmp/index" > "$tmp/work/new/MEMORY.md"
echo late > "$store/late.md"
check "apply refuses when the live store moved" \
    fails_with "changed since" "$mem" apply "$store" "$tmp/work"
check "a refused apply leaves the store alone" test -f "$store/late.md"
check "a refused apply leaves nothing behind" \
    test "$(ls "$tmp/proj")" = memory
chmod 000 "$store/late.md"
check "apply fails on a note it can't read" \
    fails_with "PermissionError" "$mem" apply "$store" "$tmp/work"
check "and puts the store back" test -f "$store/c.md"
check "and leaves nothing behind" test "$(ls "$tmp/proj")" = memory
rm -f "$store/late.md"
for _ in $(seq 160); do echo "- x"; done >> "$tmp/work/new/MEMORY.md"

"$mem" apply "$store" "$tmp/work" > /dev/null
check "apply takes a store whose index is only near its limit" \
    diff -r "$tmp/work/new" "$store"
check "apply keeps the old store as a backup" \
    diff -r "$tmp/work/old" "$tmp"/proj/memory.*.bak
check "apply leaves nothing else behind" \
    test "$(ls "$tmp/proj" | wc -l | tr -d ' ')" = 2

now="$(date -u +%Y-%m-%dT%H:%M:%S.000Z)"
entry() {
    jq -cn --arg now "$now" --argjson content "$1" --argjson more "$2" \
        '{type: "user", timestamp: $now, message: {$content}} + $more'
}
rejection="the user said:\nuse a PR\n\nNote: The user's next message may"
result() {
    jq -cn --arg text "$(printf '%b' "$1")" \
        '[{type: "tool_result", is_error: true, content: $text}]'
}
queued() {
    jq -cn --arg now "$now" --argjson more "$1" \
        '{type: "attachment", timestamp: $now, attachment:
            ({type: "queued_command", prompt: "mid-turn"} + $more)}'
}
{
    entry '"no, use\nrg"' '{"origin": {"kind": "human"}}'
    entry '[{"type": "text", "text": "a block"}]' \
        '{"origin": {"kind": "human"}}'
    entry '"noise"' '{}'
    entry '[{"type": "tool_result", "content": "noise"}]' '{}'
    entry '"noise"' '{"isMeta": true}'
    entry '"noise"' '{"origin": {"kind": "task-notification"}}'
    entry '"<command-name>noise"' '{}'
    entry '"<command-name>/x\n<command-args>an arg</command-args>"' '{}'
    queued '{"commandMode": "prompt", "origin": {"kind": "human"}}'
    queued '{"commandMode": "task-notification"}'
    echo null
    entry '"a block"' '{"origin": {"kind": "human"}, "uuid": "u1"}'
    entry '"a block"' '{"origin": {"kind": "human"}, "uuid": "u1"}'
    entry "$(result "$rejection")" \
        "{\"toolUseResult\": \"Error: The user doesn't want to proceed\"}"
    entry "$(result 'the user said: noise')" '{"toolUseResult": "Error: x"}'
    entry "$(result noise)" '{"toolUseResult": {"answers": {"Which?": "B"},
        "annotations": {"Which?": {"notes": "for now"}}}}'
    entry '"noise"' '{"timestamp": "2020-01-01T00:00:00.000Z"}'
    entry '"noise"' '{"type": "assistant"}'
    echo '{"truncated'
} > "$tmp/proj/01234567-89ab.jsonl"
for text in "no, use rg" "a block" "an arg" "mid-turn" "a block" \
    "[rejected] use a PR" "[answered] B [asked] Which? [note] for now"; do
    echo "${now%%T*} 01234567 $text"
done > "$tmp/want"
"$mem" said "$tmp/proj" > "$tmp/got"
check "said prints only what the user typed" diff "$tmp/want" "$tmp/got"
check "said marks a message it cuts" \
    grep -q "no, u \[cut\]" <("$mem" said "$tmp/proj" --width 5)

[ "$fails" -eq 0 ] || { echo "$fails failed"; exit 1; }
