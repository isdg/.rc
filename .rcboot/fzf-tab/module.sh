#!/usr/bin/env bash
# Module: fzf-tab — Tab completion through fzf. Homebrew on Darwin, a clone
# into ~/.local/share/zsh on Debian, pinned to the formula's tag.

fragment zsh/rc.d/09-fzf-tab.zsh

if [ "$RC_OS" = debian ]; then
    source "$RC_BOOT/fzf-tab/fzf_tab_debian.sh"
    step install_fzf_tab_debian ensure_fzf_tab_debian
fi
