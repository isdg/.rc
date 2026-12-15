#!/usr/bin/env bash
# Module: fonts.

source "$RC_BOOT/fonts/fonts.sh"
# Darwin's font folder, or the XDG one that fontconfig reads on Debian and
# NixOS alike.
case "$RC_OS" in
    darwin) step install_fonts_darwin ensure_fonts_darwin ;;
    *)      step install_fonts_xdg ensure_fonts_xdg ;;
esac
