#!/usr/bin/env bash
# Module: Nix, and the level-3 tool set nix/flake.lock pins on both OSes.

source "$RC_BOOT/nix/nix.sh"

link nix/nix.conf "$HOME/.config/nix/nix.conf"

_nix_shell_env
step install_nix ensure_nix
step install_nix_env ensure_nix_env
