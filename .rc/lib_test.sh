#!/usr/bin/env bash
# _rc_os names Darwin and the supported Linux distributions, and nothing else.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fails=0

source "$here/lib.sh"

# os <uname> <os-release line>: what _rc_os says on that system.
os() {
    printf '%s\n' "$2" > "$tmp/os-release"
    RC_UNAME="$1" RC_OS_RELEASE="$tmp/os-release" _rc_os
}

check() {
    local what="$1" want="$2" got="$3"
    if [ "$got" = "$want" ]; then
        echo "ok   $what"
    else
        echo "FAIL $what: want '$want', got '$got'"
        fails=$((fails + 1))
    fi
}

check "Darwin" darwin "$(os Darwin 'ID=debian')"
check "Debian" debian "$(os Linux 'ID=debian')"
check "quoted ID" debian "$(os Linux 'ID="debian"')"
check "ID_LIKE is not ID" "" "$(os Linux 'ID_LIKE=debian')"
check "Ubuntu is unsupported" "" "$(os Linux 'ID=ubuntu')"
check "NixOS" nixos "$(os Linux 'ID=nixos')"
check "Fedora is unsupported" "" "$(os Linux 'ID=fedora')"
check "no os-release" "" \
    "$(RC_UNAME=Linux RC_OS_RELEASE="$tmp/missing" _rc_os)"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
