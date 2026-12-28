#!/usr/bin/env bash
# Component: rcd — this machine as one tree of facts (shared)
#
# Installs rcd and rcctl from the source beside this file via cargo into
# ~/.cargo/bin. rcd runs under launchd (darwin/launchd) or systemd
# (rcd.service); the banner's log lines and the rc alias read rcctl.

RCD_SRC="$RC_BOOT/rcd"

ensure_rcd() {
    echo "[STEP] Verifying rcd..."
    local bin built want status=0
    want="$(cat "$DOTFILES_DIR/VERSION")"
    for bin in rcd rcctl; do
        if ! command -v "$bin" >/dev/null 2>&1; then
            echo "[FAIL] $bin not found on PATH (expected ~/.cargo/bin/$bin)"
            status=1
            continue
        fi
        built="$("$bin" --version)"
        if [ "${built##* }" = "$want" ]; then
            echo "[OK] $bin $want installed ($(command -v "$bin"))"
        else
            echo "[FAIL] $bin was built from .rc ${built##* }, this is $want" \
                "(boot.sh builds it; by hand: .rc/rcd/README.txt)"
            status=1
        fi
    done
    return "$status"
}

# A running rcd keeps the old program: start it again.
_restart_rcd() {
    [ "$(_rcd_mode)" != local ] || return 0
    if [ "$RC_OS" = darwin ]; then
        launchctl kickstart -k "gui/$(id -u)/com.local.rcd" 2>/dev/null
    else
        systemctl --user try-restart rcd.service 2>/dev/null
    fi || true
}

install_rcd() {
    echo "[STEP] Installing rcd..."

    if ! command -v cargo >/dev/null 2>&1; then
        echo "[WARN] cargo not found — install rust first" \
            "(Brewfile: brew \"rust\"). Skipping rcd."
        return 0
    fi

    _export_buildable_sdk

    echo "[INFO] cargo install --path $RCD_SRC..."
    # --locked: a rewritten Cargo.lock would leave this checkout dirty
    if cargo install --locked --path "$RCD_SRC"; then
        echo "[OK] rcd and rcctl installed to ~/.cargo/bin"
        _restart_rcd
    else
        echo "[WARN] cargo install failed — see output above."
    fi
    return 0
}
