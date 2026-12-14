#!/usr/bin/env bash
# Bootstraps a fresh debian:13 container from the committed HEAD, once per
# level (default: 1 2); boot.sh's own ensure pass is the verdict. Needs a
# Docker daemon (`colima start` on Darwin) and the network.
#
#   .rcboot/packages/debian_test.sh [level...]
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/../.." && pwd)"
image=debian:13
# A known postfix and a matching container hostname: a container cannot
# rename itself, so the isg module's hostname step must find it already set.
postfix=test
fails=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

[ $# -gt 0 ] || set -- 1 2
docker info > /dev/null 2>&1 ||
    { echo "No Docker daemon: start one (colima start)"; exit 1; }
# A bundle on stdin rather than a mount of the checkout: a worktree's .git
# points at a path the container lacks, and Colima mounts only the home.
git -C "$repo" bundle create -q "$tmp/rc.bundle" HEAD

for level in "$@"; do
    echo "== level $level"
    if docker run --rm -i --hostname "isg-debian-$postfix" "$image" bash -c "
        set -e
        cat > /tmp/rc.bundle
        chmod 644 /tmp/rc.bundle
        apt-get update -qq
        DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
            git sudo ca-certificates > /dev/null
        useradd -m -s /bin/bash isg
        echo 'isg ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/isg
        su - isg -c '
            git clone -q /tmp/rc.bundle ~/.rc &&
            mkdir -p ~/.config/isg &&
            echo $postfix > ~/.config/isg/postfix &&
            ~/.rc/.rcboot/boot.sh --level=$level'
    " < "$tmp/rc.bundle"; then
        echo "ok   level $level"
    else
        echo "FAIL level $level"
        fails=$((fails + 1))
    fi
done

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
