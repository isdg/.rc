#!/usr/bin/env bash
# Module: Nix, and the level-3 tool set nix/flake.lock pins on both OSes.

source "$RC_BOOT/nix/nix.sh"

_nix_shell_env
if _nix_unsupported; then
    return 0
fi

link nix/nix.conf "$HOME/.config/nix/nix.conf"
hook install_nix ensure_nix
hook install_nix_env ensure_nix_env
