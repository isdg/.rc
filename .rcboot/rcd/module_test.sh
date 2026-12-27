#!/usr/bin/env bash
# Runs the rcd module as on Debian, in a throwaway HOME, with systemctl
# stubbed to remember whether rcd.service runs, and the install left out.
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
chmod +x "$tmp/bin/systemctl"
PATH="$tmp/bin:$PATH"
unit="$tmp/home/.config/systemd/user/rcd.service"

run() { # install|ensure; its output lands in $tmp/out
    : > "$tmp/calls"
    (
        HOME="$tmp/home" DOTFILES_DIR="$repo" RC_BOOT="$repo/.rcboot"
        unset XDG_CONFIG_HOME
        source "$repo/.rcboot/lib.sh"
        RC_OS=debian RC_MODE="$1"
        step() { :; }
        source "$here/module.sh"
        [ "${2:-}" != restart ] || _restart_rcd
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
rm "$tmp/active"
run ensure
check "ensure fails when it does not run" said '^failures=1$'

run install
echo 'local ' > "$tmp/home/.config/isg/rcd"
run ensure
check "local: ensure fails while it is there" said '^failures=1$'
run install restart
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
