#!/usr/bin/env bash
# Module: highlight — zsh-syntax-highlighting. Homebrew on Darwin, a clone
# into ~/.local/share/zsh on Debian and NixOS.

fragment zsh/rc.d/20-highlight.zsh

if [ "$RC_OS" != darwin ]; then
    source "$RC_BOOT/highlight/syntax_clone.sh"
    step install_zsh_syntax_clone ensure_zsh_syntax_clone
fi
