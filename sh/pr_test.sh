#!/usr/bin/env bash
# Runs pr.sh against a stub gh: which lists it saves for the banner's pr line,
# and the message it merges with.
set -euo pipefail

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
pr="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/pr.sh"
cache="$tmp/cache/zsh/pr"
export XDG_CACHE_HOME="$tmp/cache" PATH="$tmp/bin:$PATH"

mkdir -p "$tmp/bin"
cat > "$tmp/bin/gh" <<'EOF'
#!/bin/sh
if [ "$1 $2" = "pr merge" ]; then
    printf '%s\n' "$@" > "$GH_MERGED"
    exit
fi
[ -n "${GH_FAIL:-}" ] && exit 1
[ "$1 $2" = "repo view" ] && echo o/here && exit
if [ "$1 $2" = "pr view" ]; then
    for filter; do :; done
    printf '%s' "$GH_PR" | jq -r "$filter"
    exit
fi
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
row() { printf 'o/%s\t%s\t%s[%s]%s[0m\t%s#%s\tt\tme\t1h\tfix/x' \
    "$1" "$2" "$e[31m" "$3" "$e" "$1" "$2"; }
export GH_ROWS="$(row a 1 '!')"$'\n'"$(row b 2 '✓')"

saved=$'o/a\t1\tt\tfix/x\t[!]\no/b\t2\tt\tfix/x\t[✓]'
rows="$(bash "$pr" list | cut -f1,2)"
check "list: one row per PR, repo and number first" \
    "$rows" $'o/a\t1\no/b\t2'
check "unfiltered list: saves each PR, its state last, no colour" \
    "$(cat "$cache")" "$saved"

GH_ROWS="$(row c 3 c)" bash "$pr" list repo:o/c >/dev/null
check "filtered list: leaves the saved one alone" \
    "$(cat "$cache")" "$saved"

GH_FAIL=1 bash "$pr" list >/dev/null || true
check "failed fetch: leaves the saved one alone" \
    "$(cat "$cache")" "$saved"

out="$(GH_ROWS= bash "$pr" list)"
check "no open PRs: no rows, an empty save" "$out|$(cat "$cache")" "|"

export GH_MERGED="$tmp/merged"
export GH_PR='{"title":"fix: a","body":"Why `a`.\r\n\r\nHow."}'

bash "$pr" merge o/a 1 <<< n
check "merge declined: nothing merged" \
    "$([[ -e $GH_MERGED ]] && echo merged)" ""

status=0
GH_FAIL=1 bash "$pr" merge o/a 1 <<< y || status=$?
check "description not fetched: fails" "$status" 1
check "description not fetched: nothing merged" \
    "$([[ -e $GH_MERGED ]] && echo merged)" ""

bash "$pr" merge o/a 1 <<< y
check "merge: title and description are the message" "$(cat "$GH_MERGED")" \
    $'pr\nmerge\n--merge\n1\n-R\no/a\n--body\nfix: a\n\nWhy `a`.\n\nHow.'

left() { { bash "$pr" merge o/a 1; cat; } <<< $'y\n\nleft'; }
check "merge in fzf: waits for enter" "$(FZF_POS=1 left)" left
check "merge in a terminal: does not wait" "$(left)" $'\nleft'

prm="$(sed -n '/^prm() {/,/^}/p' "${pr%/sh/*}/zsh/rc.d/16-fzf.zsh")"
prm() { ISGRC="${pr%/sh/*}" zsh -fc "$prm"$'\nprm "$@"' zsh "$@"; }
prm 7 <<< y
check "prm: merges the PR of this repo" \
    "$(sed -n '4p;6p' "$GH_MERGED")" $'7\no/here'

status=0
prm x 2>/dev/null || status=$?
check "prm: refuses what is not a number" "$status" 2

exit "$fail"
