#!/usr/bin/env bash
# Installs NixOS onto a fresh disk the way a real machine is installed: QEMU
# boots the official minimal ISO and expect types the installer's commands
# on its serial console. The disk is the base lima/nixos.yaml boots.
#
#   lima/nixos_install.sh
#   RC_FLAKE='github:isdg/.rc/<branch>?dir=nixos' lima/nixos_install.sh
set -euo pipefail

channel=nixos-26.11
cache="$HOME/.cache/rc/nixos"

case "$(uname -m)" in
    arm64 | aarch64) arch=aarch64 machine=virt ;;
    x86_64 | amd64)  arch=x86_64 machine=q35 ;;
    *) echo "No NixOS ISO for $(uname -m)"; exit 1 ;;
esac
case "$(uname)" in
    Darwin) accel=hvf share="$(brew --prefix)/share/qemu" ;;
    *)      accel=kvm share="" ;;
esac
# Homebrew's QEMU ships edk2 for both; Debian splits it into qemu-efi-aarch64
# (AAVMF) and ovmf, whose 2 MB OVMF_CODE.fd trixie dropped for the 4M one.
case "$arch:${share:+brew}" in
    aarch64:brew) code="$share/edk2-aarch64-code.fd" vars="" ;;
    x86_64:brew)  code="$share/edk2-x86_64-code.fd"
                  vars="$share/edk2-i386-vars.fd" ;;
    aarch64:)     code=/usr/share/AAVMF/AAVMF_CODE.fd
                  vars=/usr/share/AAVMF/AAVMF_VARS.fd ;;
    x86_64:)      code=/usr/share/OVMF/OVMF_CODE_4M.fd
                  vars=/usr/share/OVMF/OVMF_VARS_4M.fd ;;
esac

flake="${RC_FLAKE:-github:isdg/.rc?dir=nixos}#vm-$arch"
disk="$cache/base-$arch.qcow2"
if [ -e "$disk" ]; then
    echo "$disk exists; delete it to install again"
    echo "(Lima instances made from it keep their own copy)"
    exit 1
fi
mkdir -p "$cache"
tmp="$(mktemp -d "$cache/install.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

# The ISO is fetched once per release and checked against its .sha256.
url="$(curl -fsSLI -o /dev/null -w '%{url_effective}' \
    "https://channels.nixos.org/$channel/latest-nixos-minimal-$arch-linux.iso")"
iso="$cache/$(basename "$url")"
if [ ! -e "$iso" ]; then
    echo "Downloading $url"
    curl -fL -o "$iso.part" "$url"
    mv "$iso.part" "$iso"
fi
curl -fsSL -o "$iso.sha256" "$url.sha256"
(cd "$cache" && shasum -a 256 -c "$(basename "$iso").sha256")

# The firmware variables must match the code's size, and start empty.
if [ -n "$vars" ]; then
    cp "$vars" "$tmp/vars.fd"
else
    truncate -s "$(wc -c < "$code")" "$tmp/vars.fd"
fi
qemu-img create -q -f qcow2 "$tmp/disk.qcow2" 20G

loader="BOOT$([ "$arch" = aarch64 ] && echo AA64 || echo X64).EFI"
export RC_FLAKE_REF="$flake" RC_LOADER="$loader"
expect -f "$(dirname "$0")/nixos_install.exp" -- \
    "qemu-system-$arch" -machine "$machine" -accel "$accel" -cpu host \
    -smp 4 -m 4G -display none -serial stdio -monitor none \
    -drive "if=pflash,format=raw,readonly=on,file=$code" \
    -drive "if=pflash,format=raw,file=$tmp/vars.fd" \
    -drive "if=none,id=disk,format=qcow2,file=$tmp/disk.qcow2" \
    -device virtio-blk-pci,drive=disk,serial=rcnixos \
    -drive "if=none,id=iso,format=raw,readonly=on,file=$iso" \
    -device virtio-blk-pci,drive=iso \
    -netdev user,id=net -device virtio-net-pci,netdev=net

mv "$tmp/disk.qcow2" "$disk"
echo "Installed $flake -> $disk"
