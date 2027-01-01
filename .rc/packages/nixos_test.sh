#!/usr/bin/env bash
# _ensure_system passes on the system HEAD builds, only warns about
# uncommitted changes, and fails when HEAD moved without a rebuild.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fails=0
source "$here/nixos.sh"

DOTFILES_DIR="$tmp/repo"
export RC_ISG_DIR="$tmp"
running="" built=/system
nixos-version() { echo "$running"; }
nix() { echo "$built"; }
readlink() { echo /system; }

commit() {
    echo "$1" > "$DOTFILES_DIR/file"
    git -C "$DOTFILES_DIR" add file
    git -C "$DOTFILES_DIR" -c user.name=t -c user.email=t@t \
        -c commit.gpgsign=false -c core.hooksPath=/dev/null \
        commit -qm "$1"
}

# check <what> <pass|fail> <text the output must hold>
check() {
    local got=pass
    _ensure_system > "$tmp/out" 2>&1 || got=fail
    if [ "$got" = "$2" ] && grep -qF "$3" "$tmp/out"; then
        echo "ok   $1"
    else
        echo "FAIL $1: $got"
        cat "$tmp/out"
        fails=$((fails + 1))
    fi
}

git init -q "$DOTFILES_DIR"
commit one
one="$(git -C "$DOTFILES_DIR" rev-parse HEAD)"

running="$one"
check "HEAD's system" pass "[OK] Running the system HEAD builds"
built=/other
check "another system" fail "[FAIL] Running /system"
built=/system running="$one-dirty"
check "a dirty build on a clean tree" fail "not a commit"

echo edit > "$DOTFILES_DIR/file"
check "a dirty build on a modified tree" pass "[WARN] Uncommitted"
running="$one"
check "HEAD's system on a modified tree" pass "[WARN] Uncommitted"
commit two
echo edit > "$DOTFILES_DIR/file"
check "no rebuild since HEAD moved" fail "run boot.sh"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
