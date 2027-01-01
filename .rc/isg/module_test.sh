#!/usr/bin/env bash
# The hostname ends in the machine id's first 4 characters in a VM only:
# sysctl and systemd-detect-virt are stubbed to play each kind of machine.
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
fails=0

export XDG_CONFIG_HOME="$tmp"
mkdir "$tmp/isg"
echo sigma > "$tmp/isg/postfix"
printf 7c1e90ab > "$tmp/isg/machine_id"

step() { :; }
hook() { :; }
source "$here/module.sh"

id() { echo isg; }
sysctl() { echo "$hv"; }
systemd-detect-virt() {
    case "$1" in
        --container) [ "$virt" = container ] ;;
        --vm) [ "$virt" != none ] ;; # a container still sees its VM
    esac
}

check() {
    local what="$1" want="$2" got
    got="$(_isg_hostname)"
    if [ "$got" = "$want" ]; then
        echo "ok   $what"
    else
        echo "FAIL $what: want '$want', got '$got'"
        fails=$((fails + 1))
    fi
}

RC_OS=darwin
hv=0 check "a Mac" isg-darwin-sigma
hv=1 check "a macOS VM" isg-darwin-sigma-7c1e
hv="" check "a Mac without the sysctl" isg-darwin-sigma
RC_OS=debian
virt=none check "a Debian box" isg-debian-sigma
virt=vm check "a Debian VM" isg-debian-sigma-7c1e
virt=container check "a container in a VM" isg-debian-sigma
RC_OS=nixos
virt=vm check "a NixOS VM" isg-nixos-sigma-7c1e
unset -f systemd-detect-virt
RC_OS=debian
PATH="$tmp/none:/usr/bin:/bin" check "no systemd-detect-virt" isg-debian-sigma

printf e09b1122 > "$tmp/isg/machine_id"
RC_OS=darwin
hv=1 check "a second VM on one postfix" isg-darwin-sigma-e09b

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
