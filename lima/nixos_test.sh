#!/usr/bin/env bash
# Boots a throwaway NixOS VM from the base disk (lima/nixos_install.sh) with
# this checkout's committed HEAD: its first boot switches the system to the
# flake at HEAD and bootstraps, then boot.sh --ensure inside is the verdict.
#
#   lima/nixos_test.sh [level]
set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/.." && pwd)"
name="nixos-test-$$"
level="${1:-3}"

trap 'limactl delete --force "$name" > /dev/null 2>&1' EXIT

# Lima mounts the home read-only, so the VM clones this checkout directly.
if ! limactl start --name="$name" --tty=false --timeout=60m \
    --param Repo="$repo" --param Postfix=test --param Level="$level" \
    "$here/nixos.yaml"; then
    echo "FAIL the VM did not boot and bootstrap"
    exit 1
fi

# Quoted, so ~ is the VM's home: the Mac's would reach its own checkout
# through the mount.
if limactl shell "$name" sh -c \
    "~/.rc/.rcboot/boot.sh --ensure --level=$level"; then
    echo "ok   NixOS VM at level $level"
    limactl shell "$name" readlink /run/current-system
else
    echo "FAIL NixOS VM at level $level"
    exit 1
fi
