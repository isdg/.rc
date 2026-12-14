#!/usr/bin/env bash
# Component: Package installation (Darwin)

# darwin/Brewfile cuts itself to the bootstrap level, read from
# HOMEBREW_RC_LEVEL: brew drops every variable without that prefix.
_bundle() {
    HOMEBREW_RC_LEVEL="$RC_LEVEL" \
        brew bundle "$@" --file="$DOTFILES_DIR/darwin/Brewfile"
}

ensure_packages_darwin() {
    echo "[STEP] Verifying packages (Brewfile, level $RC_LEVEL)..."
    local failed=0
    if _bundle check > /dev/null 2>&1; then
        echo "[OK] All Brewfile packages installed"
    else
        echo "[FAIL] Some Brewfile packages are missing:"
        _bundle check 2>&1 | grep -v "^Using" || true
        failed=1
    fi
    ensure_commands || failed=1
    return $failed
}

install_packages_darwin() {
    echo "[STEP] Installing required packages (Brewfile, level $RC_LEVEL)..."

    # Update Homebrew (ignore errors from broken casks)
    brew update || echo "[WARN] brew update had warnings, continuing..."

    # Link/cask failures (e.g. MacVim conflicts) don't abort bootstrap; the
    # ensure pass at the end of boot.sh counts what is still missing.
    if _bundle; then
        echo "[OK] Packages installed"
    else
        echo "[WARN] brew bundle failed; the ensure pass lists what is missing"
    fi
}
