#!/usr/bin/env bash
# Module: the package set — darwin/Brewfile, or the distro package manager;
# ensure also checks the commands every system must provide (commands.sh).

source "$RC_BOOT/packages/commands.sh"
source "$RC_BOOT/packages/$RC_OS.sh"
step "install_packages_$RC_OS" "ensure_packages_$RC_OS"
