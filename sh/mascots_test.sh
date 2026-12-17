#!/usr/bin/env bash
# mascots.sh: the status lines of a splash fill columns SPLASH_ROWS tall,
# so the line after a full column starts the next one.
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/mascots.sh"

fail=0
check() {
    if [[ "$2" == "$3" ]]; then
        echo "ok   $1"
    else
        printf 'FAIL %s\n  want: %q\n  got:  %q\n' "$1" "$3" "$2"
        fail=1
    fi
}

# The splash without colour, each row from its status on.
rows() {
    splash_render light title "$1" | sed $'s/\e\\[[0-9;]*m//g' |
        grep -o 'a[0-9].*' || true
}

status=''
for i in 1 2 3 4 5 6 7 8 9 10 11; do status+="a$i  now\n"; done
out="$(rows "$status")"
check "eleven lines make three columns" "$(wc -l <<< "$out" | tr -d ' ')" 5
check "the eleventh starts the third" "$(sed -n 1p <<< "$out")" \
    "a1  now            a6  now            a11  now"
check "a short row ends unpadded" "$(sed -n 2p <<< "$out")" \
    "a2  now            a7  now"
check "three lines stay in one column" "$(rows 'a1 x\na2 y\na3 z')" \
    $'a1 x\na2 y\na3 z'

exit "$fail"
