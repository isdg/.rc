#!/usr/bin/env bash
# Component: Emacs config

# Emacs reads the first of these it finds and never gets to
# ~/.config/emacs/init.el, so the link alone would report [OK] while unused.
ensure_emacs() {
    echo "[STEP] Verifying Emacs reads ~/.config/emacs..."
    local f failed=0
    for f in "$HOME/.emacs" "$HOME/.emacs.el" "$HOME/.emacs.d"; do
        if [ -e "$f" ]; then
            echo "[FAIL] $f shadows ~/.config/emacs/init.el"
            failed=1
        fi
    done
    [ "$failed" -eq 0 ] && echo "[OK] No init file shadows it"
    return "$failed"
}
