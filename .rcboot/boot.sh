#!/usr/bin/env bash
#
# Bootstrap script for Darwin, Debian and NixOS
# Assembles modular components for dotfiles setup
#
# Usage:
#   ./boot.sh             — install / configure everything (level 3), then
#                           verify it as --ensure does; exits non-zero on
#                           any failed check
#   ./boot.sh --level=N   — up to level N; fragments above it are switched off
#   ./boot.sh --ensure    — verify, with or without --level (no changes)
#
# Levels (.rcboot/modules): 0 bare (nothing yet), 1 core (zsh, tmux, vim,
# git), 2 tools (fzf, zoxide, delta, bat, tig), 3 full (nvim, plugins, GUI
# apps, toolchains). Modules branch on the OS themselves ($RC_OS).
#
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOTFILES_DIR="$(dirname "$SCRIPT_DIR")"
export DOTFILES_DIR

source "$SCRIPT_DIR/lib.sh"
parse_args "$@"

case "$RC_OS" in
    darwin) OS_NAME=Darwin ;;
    debian)
        OS_NAME=Debian
        # Everything this script installs because the distro's own copy is too
        # old — neovim, bat, delta — lands in ~/.local/bin, which only .zshrc
        # puts on PATH. This script runs under bash, so without this line both
        # the install steps and every --ensure check measure the older /usr/bin
        # copy and report a failure on a machine that is actually fine.
        export PATH="$HOME/.local/bin:$HOME/.elan/bin:$PATH"
        ;;
    nixos)
        OS_NAME=NixOS
        # Lima provisions before the interactive shell sets the user PATH.
        export PATH="$HOME/.cargo/bin:$HOME/go/bin:$PATH"
        ;;
    *)
        echo "[FAIL] Unsupported system:" \
            "boot.sh knows Darwin, Debian and NixOS" >&2
        exit 1
        ;;
esac

# ── Install pass ──────────────────────────────────────────────────────────────
installed=false
if [ "$RC_MODE" = install ]; then
    echo "=========================================="
    echo "  Dotfiles Bootstrap for $OS_NAME"
    echo "  Level: $RC_LEVEL"
    echo "=========================================="
    echo ""

    run_modules "$RC_LEVEL"

    # Install steps carry on past some failures (a cask that will not link, a
    # download that 404s), so the run ends with the ensure pass rather than
    # announcing success over a box that is not ready.
    installed=true
    RC_MODE=ensure
    RC_FAILURES=0
    RC_FINALLY=()
fi

# ── Ensure pass ───────────────────────────────────────────────────────────────
echo "=========================================="
echo "  Dotfiles Verify for $OS_NAME"
echo "  Level: $RC_LEVEL"
# Reported, never counted: being behind origin/main is not a broken box.
echo "  Version: .rc $(bash "$DOTFILES_DIR/sh/rcversion.sh" \
    "$DOTFILES_DIR" 2>/dev/null || echo "unknown, no VERSION")"
echo "=========================================="
echo ""

set +e  # collect all failures instead of stopping at first
run_modules "$RC_LEVEL"
FAILURES=$RC_FAILURES

echo "=========================================="
if [ "$FAILURES" -ne 0 ]; then
    echo "  $FAILURES check(s) failed!"
elif $installed; then
    echo "  Installation Complete!"
else
    echo "  All checks passed!"
fi
echo "=========================================="

if $installed && [ "$FAILURES" -eq 0 ]; then
    echo ""
    echo "Next steps:"
    echo "  1. Restart your terminal (or run: exec zsh)"
    echo "  2. Open Vim and verify plugins loaded correctly"
    if [ "$RC_LEVEL" -lt 3 ]; then
        echo ""
        echo "Level $RC_LEVEL: no nvim plugins, vim plugins, tmux plugins,"
        echo "language toolchains or side tools. Run ./.rcboot/boot.sh for"
        echo "the full set."
    fi
    echo ""
elif $installed; then
    echo ""
    echo "Fix the [FAIL] lines above, then: ./.rcboot/boot.sh --ensure"
fi
exit "$FAILURES"
