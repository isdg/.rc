#!/usr/bin/env bash
# Module: Emacs, run in the terminal.

link emacs/init.el "$HOME/.config/emacs/init.el"

source "$RC_BOOT/emacs/emacs.sh"
step - ensure_emacs
