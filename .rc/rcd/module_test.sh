#!/usr/bin/env bash
# Runs the rcd module as on Debian, in a throwaway HOME, with cargo stubbed
# and systemctl stubbed to remember whether rcd.service runs.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(dirname "$(dirname "$here")")"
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

mkdir -p "$tmp/bin" "$tmp/home/.config/isg"
cat > "$tmp/bin/systemctl" <<EOF
#!/bin/sh
[ ! -e "$tmp/no-manager" ] || exit 1
echo "\$*" >> "$tmp/calls"
case "\$*" in
    *enable\ --now*) touch "$tmp/active" ;;
    *disable\ --now*) rm -f "$tmp/active" ;;
    *is-active*) [ -e "$tmp/active" ] ;;
esac
EOF
sed -i.bak 's/\*enable --now\*/*\\ enable\\ --now*/' "$tmp/bin/systemctl"
printf '#!/bin/sh\necho "cargo $*" >> "%s"\n' "$tmp/calls" > "$tmp/bin/cargo"
chmod +x "$tmp/bin/systemctl" "$tmp/bin/cargo"
PATH="$tmp/bin:$PATH"
unit="$tmp/home/.config/systemd/user/rcd.service"

run() { # install|ensure [function to call after]; output in $tmp/out
    : > "$tmp/calls"
    (
        HOME="$tmp/home" DOTFILES_DIR="$repo" RC_BOOT="$repo/.rc"
        unset XDG_CONFIG_HOME
        source "$repo/.rc/lib.sh"
        RC_OS=debian RC_MODE="$1"
        step() { :; }
        source "$here/module.sh"
        [ $# -lt 2 ] || "$2"
        echo "failures=$RC_FAILURES"
    ) > "$tmp/out" 2>&1
}
said() { grep -q -- "$1" "$tmp/out"; }
no() { ! "$@"; }

run install
check "the daemon mode links and starts the unit" test -L "$unit"
check "...which runs" test -e "$tmp/active"
run ensure
check "...and passes ensure" said '^failures=0$'
run install install_rcd
check "built from this checkout, its lock file kept" \
    grep -qxF "cargo install --locked --path $repo/.rc/rcd" "$tmp/calls"
check "...and started again" grep -q try-restart "$tmp/calls"

programs() { # version: what rcd and rcctl say they are
    local bin
    for bin in rcd rcctl; do
        printf '#!/bin/sh\necho "%s %s"\n' "$bin" "$1" > "$tmp/bin/$bin"
        chmod +x "$tmp/bin/$bin"
    done
}
programs "$(cat "$repo/VERSION")"
run ensure ensure_rcd
check "ensure passes with this checkout's build" no said '^\[FAIL\]'
programs 0.0.1
run ensure ensure_rcd
check "...and fails when a build left the old one" \
    said '^\[FAIL\] rcd was built from .rc 0.0.1'

rm "$tmp/active"
run ensure
check "ensure fails when it does not run" said '^failures=1$'

run install
echo 'local ' > "$tmp/home/.config/isg/rcd"
run ensure
check "local: ensure fails while it is there" said '^failures=1$'
run install _restart_rcd
check "local: stopped" no test -e "$tmp/active"
check "...unlinked" no test -L "$unit"
check "...and not started by a reinstall" no grep -q restart "$tmp/calls"
run ensure
check "...and then passes ensure" said '^failures=0$'

rm "$tmp/home/.config/isg/rcd"
touch "$tmp/no-manager"
run install
check "no user manager: linked, and skipped" said '^\[SKIP\]'
check "...without a failure" said '^failures=0$'

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
