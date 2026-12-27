#!/usr/bin/env bash
# Component: rcd — this machine as one tree of facts (shared)
#
# Clones the rcd repo if needed and installs rcd and rcctl via cargo into
# ~/.cargo/bin. rcd runs under launchd (darwin/launchd) or systemd
# (rcd/rcd.service); the banner's log lines and the rc alias read rcctl.

RCD_REPO="https://github.com/isdg/rcd.git"
RCD_SRC="$HOME/rcd"

ensure_rcd() {
    echo "[STEP] Verifying rcd..."
    local bin status=0
    for bin in rcd rcctl; do
        if command -v "$bin" >/dev/null 2>&1; then
            echo "[OK] $bin installed ($(command -v "$bin"))"
        else
            echo "[FAIL] $bin not found on PATH (expected ~/.cargo/bin/$bin)"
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

    if [ ! -d "$RCD_SRC/.git" ]; then
        echo "[INFO] Cloning rcd into $RCD_SRC..."
        git clone "$RCD_REPO" "$RCD_SRC" || {
            echo "[WARN] git clone failed — skipping rcd."
            return 0
        }
    else
        echo "[INFO] rcd source present at $RCD_SRC — pulling latest..."
        git -C "$RCD_SRC" pull --ff-only ||
            echo "[WARN] git pull rcd failed — building it as it is."
    fi

    _export_buildable_sdk

    echo "[INFO] cargo install --path $RCD_SRC..."
    if cargo install --path "$RCD_SRC"; then
        echo "[OK] rcd and rcctl installed to ~/.cargo/bin"
        _restart_rcd
    else
        echo "[WARN] cargo install failed — see output above."
    fi
    return 0
}
