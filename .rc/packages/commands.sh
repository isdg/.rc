#!/usr/bin/env bash
# Component: the commands each level must provide, on every system. Each
# system installs them its own way; this one list is what ensure checks, so
# a package one system forgets shows up as a failure there.

# True when the bootstrap level includes level $1.
_level() { [ "${RC_LEVEL:-3}" -ge "$1" ]; }

# Required commands fail ensure when absent; optional ones are reported.
# Optional: nom and glow are not packaged everywhere and prettier needs npm.
ensure_commands() {
    local failed=0 cmd
    local required=() optional=()
    if _level 1; then
        required+=(zsh git curl wget tmux vim)
        optional+=(mg rsync gpg)
    fi
    if _level 2; then
        required+=(fzf rg tig)
        optional+=(gh zoxide direnv jq tree htop emacs fd)
    fi
    if _level 3; then
        required+=(nvim)
        optional+=(w3m sd prettier nom glow go cargo qemu-img)
        optional+=(gdb lldb dlv py-spy rr)
        optional+=(claude codex pyright-langserver)
    fi

    for cmd in "${required[@]}"; do
        if command -v "$cmd" > /dev/null 2>&1; then
            echo "[OK] $cmd"
        else
            echo "[FAIL] $cmd not found"
            failed=1
        fi
    done
    for cmd in "${optional[@]}"; do
        if command -v "$cmd" > /dev/null 2>&1; then
            echo "[OK] $cmd"
        else
            echo "[SKIP] $cmd not found (optional)"
        fi
    done
    return $failed
}
