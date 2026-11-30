#!/usr/bin/env bash
# Runs palace.zsh's shot and sw on a throwaway vault with plc, an editor
# stub recording what it opens: -i writes without opening, -o opens, and
# -o alone opens the shot taken last.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/vault" "$tmp/home"
printf '#!/bin/sh\nprintf %%s "$2" > "%s/opened"\n' "$tmp" > "$tmp/editor"
chmod +x "$tmp/editor"
export PALACE_DIR="$tmp/vault" PLC_HOME="$tmp/home" EDITOR="$tmp/editor"
plc init >/dev/null

# $@: a palace command. Prints what it printed, then what the editor opened.
run() {
    rm -f "$tmp/opened"
    local out
    out=$(zsh -f -c 'source "$1/zsh/palace.zsh"; shift; "$@"' _ "$repo" "$@")
    echo "$out|$(cat "$tmp/opened" 2>/dev/null)"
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

got=$(run shot -i one -x a)
inline=${got%|}
check "-i writes, prints, opens nothing" "$got" "$inline|"
check "-i writes the text" "$(tail -n 1 "$inline")" "one"

got=$(run shot -i two -x b -o)
opened=${got#|}
check "-i -o opens what it wrote" "$(tail -n 1 "$opened")" "two"

check "-o alone opens the shot taken last" "$(run shot -o)" "|$opened"

for bundle in -oi -io -Hoi; do
    got=$(run shot "$bundle" "text ${bundle#-}" -x "${bundle#-}")
    opened=${got#|}
    check "$bundle opens what it wrote" "$(tail -n 1 "$opened")" \
        "text ${bundle#-}"
done
check "-Hoi writes no stamp" "$(cat "$opened")" "text Hoi"

got=$(run shot -x c)
check "plain shot opens a new one" "${got:0:1}${got: -5}" "|+c.md"

weekly=$(plc config weekly)
got=$(run sw -i three)
check "sw -i writes beside the weekly notes" "${got%/*}" "$weekly"
check "sw -o opens the weekly shot taken last" "$(run sw -o)" "|${got%|}"

got=$(run daily --fold)
check "dl --fold lists the notes, opens nothing" "${got: -1}" "|"
check "dl --fold folds into today's note" "${got%|}" \
    "$(plc daily --check | cut -f2)"
check "dl --fold again has nothing to list" "$(run daily --fold)" "|"
got=$(run weekly --fold)
check "wk --fold lists the notes, opens nothing" "${got: -1}" "|"
check "wk --fold again has nothing to list" "$(run weekly --fold)" "|"
exit "$fail"
