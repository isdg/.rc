#!/usr/bin/env bash
# First boot exercises the public clone. A bundle then tests this checkout's
# committed HEAD without sharing the host filesystem or credentials.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/.." && pwd)"
profile="$here/nixos-persistent-isolated.yaml"
level="${1:-3}"
rev="$(git -C "$repo" rev-parse HEAD)"

tmp="$(mktemp -d /tmp/rc-lima.XXXXXXXX)"
export LIMA_HOME="$tmp/lima"
name=nixos-isolated-test

cleanup() {
    if [ -d "$LIMA_HOME/$name" ]; then
        limactl delete --force "$name" || return 1
    fi
    rm -rf "$tmp"
}
trap cleanup EXIT

guest() {
    limactl shell --workdir / "$name" "$@"
}

check_isolation() {
    guest sh -ec '
        test ! -e "$1"
        test -z "${SSH_AUTH_SOCK:-}"
        test ! -S /run/host-services/ssh-auth.sock
        sudo -n true
        if findmnt -rn -t virtiofs,9p,fuse.sshfs; then
            echo "FAIL host filesystem mounted" >&2
            exit 1
        fi
    ' sh "$repo/lima/nixos_isolated_test.sh"
    echo "ok   no host mounts or forwarded agent"
}

limactl validate "$here/nixos.yaml" "$profile"
git -C "$repo" bundle create "$tmp/rc.bundle" HEAD
limactl start --name="$name" --tty=false --timeout=60m \
    --param Postfix=test --param Level="$level" "$profile"

check_isolation
guest sh -ec '
    test -f ~/.config/isg/.lima-bootstrapped
    git -C ~/.rc ls-remote --exit-code origin HEAD
    ~/.rc/.rc/boot.sh --ensure --level="$1"
' sh "$level"

limactl copy --backend=scp "$tmp/rc.bundle" "$name:/tmp/rc.bundle"
guest sh -ec '
    cd ~/.rc
    git fetch /tmp/rc.bundle HEAD
    git checkout --force --detach FETCH_HEAD  # claude edits settings.json
    test "$(git rev-parse HEAD)" = "$1"
    .rc/boot.sh --level="$2"
    echo "$1" > ~/.persistence-test
' sh "$rev" "$level"

limactl stop "$name"
limactl start --tty=false "$name"
check_isolation
guest sh -ec '
    test "$(cat ~/.persistence-test)" = "$1"
    test "$(nixos-version --configuration-revision)" = "$1"
    ~/.rc/.rc/boot.sh --ensure --level="$2"
    readlink /run/current-system
' sh "$rev" "$level"
echo "ok   persistent isolated NixOS at level $level"
