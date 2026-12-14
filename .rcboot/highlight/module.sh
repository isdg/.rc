#!/usr/bin/env bash
# Module: highlight — zsh-syntax-highlighting. Homebrew on Darwin, a clone
# into ~/.local/share/zsh on Debian.

fragment zsh/rc.d/20-highlight.zsh

if [ "$RC_OS" = debian ]; then
    source "$RC_BOOT/highlight/syntax_debian.sh"
    step install_zsh_syntax_debian ensure_zsh_syntax_debian
fi
