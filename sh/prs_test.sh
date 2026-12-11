#!/usr/bin/env bash
# Runs prs.sh list against a stub gh, and checks which lists it saves for the
# banner's prs line.
set -euo pipefail

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
prs="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/prs.sh"
cache="$tmp/cache/zsh/prs"
export XDG_CACHE_HOME="$tmp/cache" PATH="$tmp/bin:$PATH"

mkdir -p "$tmp/bin"
cat > "$tmp/bin/gh" <<'EOF'
#!/bin/sh
[ -n "${GH_FAIL:-}" ] && exit 1
printf '%s' "$GH_ROWS"
EOF
chmod +x "$tmp/bin/gh"

fail=0
check() {
    if [[ "$2" == "$3" ]]; then
        echo "ok   $1"
    else
        printf 'FAIL %s\n  want: %q\n  got:  %q\n' "$1" "$3" "$2"
        fail=1
    fi
}

e=$'\e'
row() { printf 'o/%s\t%s\t%s[%s]%s[0m\t%s#%s\tt\tme\t1h' \
    "$1" "$2" "$e[31m" "$3" "$e" "$1" "$2"; }
export GH_ROWS="$(row a 1 '!')"$'\n'"$(row b 2 '✓')"

rows="$(bash "$prs" list | cut -f1,2)"
check "list: one row per PR, repo and number first" \
    "$rows" $'o/a\t1\no/b\t2'
check "unfiltered list: saves each state cell, colour stripped" \
    "$(cat "$cache")" $'[!]\n[✓]'

GH_ROWS="$(row c 3 c)" bash "$prs" list repo:o/c >/dev/null
check "filtered list: leaves the saved one alone" \
    "$(cat "$cache")" $'[!]\n[✓]'

GH_FAIL=1 bash "$prs" list >/dev/null || true
check "failed fetch: leaves the saved one alone" \
    "$(cat "$cache")" $'[!]\n[✓]'

out="$(GH_ROWS= bash "$prs" list)"
check "no open PRs: no rows, an empty save" "$out|$(cat "$cache")" "|"

exit "$fail"
