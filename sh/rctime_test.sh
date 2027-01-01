#!/usr/bin/env bash
# rctime.sh against a throwaway home whose .zshrc sources one slow file.
set -euo pipefail

script="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/rctime.sh"
tmp="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" ZDOTDIR="$tmp"

fail=0
check() {
    if [[ "$2" == "$3" ]]; then
        echo "ok   $1"
    else
        printf 'FAIL %s\n  want: %q\n  got:  %q\n' "$1" "$3" "$2"
        fail=1
    fi
}

echo 'nap() { sleep 0.2 }; nap' > "$tmp/slow.zsh"
cat > "$tmp/.zshrc" <<'EOF'
source ~/slow.zsh
: 3456789012345678901234567890123456789éééé; sleep 0.05
print noise; print noise >&2
_banner_ms=42
zshexit() { sleep 0.3 }
EOF

out="$(bash "$script" 3)"
check "the banner's own number, its median" \
    "$(sed -n 1p <<< "$out")" "42 ms  median of 3, 42 to 42"
check "the slow file leads the files" \
    "$(sed -n '/^by file/{n;s/^ *[0-9.]*  //p;}' <<< "$out")" "~/slow.zsh"
check "the slow line leads the lines" \
    "$(sed -n '/^slowest/{n;s/^ *[0-9.]*  //p;}' <<< "$out")" \
    "~/slow.zsh:1  sleep 0.2"
check "a command cut inside a character is still listed" \
    "$(grep -c '.zshrc:2  : 3456789' <<< "$out")" 1
total="$(sed -n 's/^by file, of \([0-9]*\).*/\1/p' <<< "$out")"
check "the exit hook is left out" "$((total >= 200 && total < 500))" 1

for arg in 0 x -1 '1 2'; do
    # shellcheck disable=SC2086
    bash "$script" $arg > /dev/null 2>&1 && rc=0 || rc=$?
    check "usage: rctime $arg" "$rc" 2
done

: > "$tmp/.zshrc"
out="$(bash "$script" 1 2>&1)" && rc=0 || rc=$?
check "no startup time fails" "$rc $out" \
    "1 rctime: the shell reports no startup time"

exit "$fail"
