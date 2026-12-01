#!/usr/bin/env bash
# Runs the Neovim plugin steps under set -e on a PATH without nvim, as on a
# machine whose nix module was skipped or failed.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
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

mkdir -p "$tmp/bin"

# run <function>: one step under set -e, as boot.sh's install pass runs it.
run() {
    (
        set -e
        unset XDG_DATA_HOME
        HOME="$tmp/home" PATH="$tmp/bin"
        source "$here/plugins.sh"
        "$1"
        echo "returned"
    ) > "$tmp/out" 2>&1
}
said() { grep -q -- "$1" "$tmp/out"; }

run install_nvim_plugins
check "install without nvim says it skips" said '^\[SKIP\] nvim not installed'
check "...and the run goes on" said '^returned$'
check "...without cloning lazy.nvim" test ! -e "$tmp/home/.local/share/nvim"

run ensure_nvim_plugins
check "ensure without nvim says it skips" said '^\[SKIP\] nvim not installed'
check "...and passes" said '^returned$'

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
