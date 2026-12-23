#!/usr/bin/env bash
# Exercises memory.py against throwaway stores.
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

good='{"read": {"normal": {"mac/claude": "2026-12-01T10:00:00.000Z"}},
    "folders": ["/a"], "queued": ["s1"],
    "rejected": [{"date": "2026-12-01", "proposal": "p", "sessions": []}]}'
echo "$good" > "$tmp/state"
same() { diff <(jq -S . "$1") <(jq -S . "$2"); }
"$mem" remember "$tmp/none/memory" "$tmp/state"
check "remember creates a missing store" \
    same "$tmp/state" "$tmp/none/memory/.dream.json"
echo '- [Gone](gone.md)' > "$tmp/none/memory/MEMORY.md"
"$mem" remember "$tmp/none/memory" "$tmp/state"
check "remember doesn't mind faulty notes" \
    same "$tmp/state" "$tmp/none/memory/.dream.json"
for bad in '[]' '{"read": {}}' "${good/normal/usual}" "${good/2026-12-01T/x}" \
    "${good/\"s1\"/1}" "${good/proposal/idea}" '{'; do
    echo "$bad" > "$tmp/bad"
    check "remember refuses ${bad:0:24}..." \
        fails_with "$tmp/bad" "$mem" remember "$store" "$tmp/bad"
done
"$mem" stage "$store" "$tmp/work2"
"$mem" remember "$store" "$tmp/state"
sleep 1
"$mem" apply "$store" "$tmp/work2" > /dev/null
check "apply keeps the state saved since staging" \
    same "$tmp/state" "$store/.dream.json"

[ "$fails" -eq 0 ] || { echo "$fails failed"; exit 1; }
