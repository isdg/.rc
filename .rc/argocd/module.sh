#!/usr/bin/env bash
# Module: argocd CLI (Debian only — Darwin takes it from the Brewfile).

[ "$RC_OS" = debian ] || return 0

source "$RC_BOOT/argocd/argocd_debian.sh"
step install_argocd_debian ensure_argocd_debian
