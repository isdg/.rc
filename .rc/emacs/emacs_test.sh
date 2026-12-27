#!/usr/bin/env bash
# ensure_emacs against a throwaway HOME: clean, then each file that would
# shadow ~/.config/emacs/init.el.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$here/emacs.sh"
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

passes() { HOME="$tmp" ensure_emacs > /dev/null; }
fails_on() {
    touch "$tmp/$1"
    ! HOME="$tmp" ensure_emacs > /dev/null
    local status=$?
    rm "$tmp/$1"
    return "$status"
}

check "passes with no shadowing init file" passes
check "fails on ~/.emacs" fails_on .emacs
check "fails on ~/.emacs.el" fails_on .emacs.el
mkdir "$tmp/.emacs.d"
check "fails on ~/.emacs.d" eval '! passes'
rmdir "$tmp/.emacs.d"

if [ "$fails" -eq 0 ]; then echo "all passed"; else exit 1; fi
