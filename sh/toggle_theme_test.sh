#!/usr/bin/env bash
# Exercises toggle_theme.sh (alias tt) from a throwaway copy of the repo
# layout, with defaults, tmux and uname stubbed, so nothing live changes.
set -euo pipefail

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
here="$(dirname "${BASH_SOURCE[0]}")"
mkdir -p "$tmp/sh" "$tmp/bin" "$tmp/home"
cp "$here/toggle_theme.sh" "$here/mascots.sh" "$tmp/sh/"
printf '#!/bin/sh\necho "$*" >> "%s/defaults.log"\n' "$tmp" \
    > "$tmp/bin/defaults"
printf '#!/bin/sh\nexit 1\n' > "$tmp/bin/tmux"
printf '#!/bin/sh\necho "$FAKE_UNAME"\n' > "$tmp/bin/uname"
chmod +x "$tmp/bin/"*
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

tt() { # uname
    : > "$tmp/defaults.log"
    HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home/.config" \
        PATH="$tmp/bin:$PATH" FAKE_UNAME="$1" \
        bash "$tmp/sh/toggle_theme.sh" > "$tmp/out" 2>/dev/null
}
mode() { [ "$(cat "$tmp/home/.config/isg/theme")" = "$1" ]; }
called() { [ "$(cat "$tmp/defaults.log")" = "$1" ]; }
lists() { grep -q "$1" "$tmp/out"; }
omits() { ! lists "$1"; }
key=NSRequiresAquaSystemAppearance

check "from no mode file, toggles to dark" tt Darwin
check "...the mode file says dark" mode dark
check "...Preview follows the system" \
    called "delete com.apple.Preview $key"
check "...the splash lists Preview" lists prvw

check "toggles back to light" tt Darwin
check "...the mode file says light" mode light
check "...Preview is pinned to Aqua" \
    called "write com.apple.Preview $key -bool true"

check "on Linux, still toggles" tt Linux
check "...the mode file says dark" mode dark
check "...Preview is left alone" called ""
check "...the splash omits Preview" omits prvw

[ "$fails" -eq 0 ]
