#!/usr/bin/env bash
# Evaluates the level-3 tool set for every system it targets, from whichever
# OS runs this: a package missing or unsupported on one fails here, before a
# fresh boot of that OS finds out. Needs Nix; builds nothing.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fails=0
nx() { nix --extra-experimental-features 'nix-command flakes' "$@"; }

command -v nix > /dev/null 2>&1 || { echo "skip: Nix not installed"; exit 0; }

for system in aarch64-darwin aarch64-linux x86_64-linux; do
    if out="$(nx eval --raw \
        "path:$here#packages.$system.default.drvPath" 2>&1)"; then
        echo "ok   $system evaluates"
    else
        echo "FAIL $system:" \
            "$(printf '%s\n' "$out" | grep 'error: .' | tail -1 | sed 's/^ *//')"
        fails=$((fails + 1))
    fi
done

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
