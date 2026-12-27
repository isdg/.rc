#!/usr/bin/env bash
# Component: rcd — this machine as one tree of facts (shared)
#
# Clones the rcd repo if needed and installs rcctl via cargo into
# ~/.cargo/bin. The banner's log lines and the rc alias read it.

RCD_REPO="https://github.com/isdg/rcd.git"
RCD_SRC="$HOME/rcd"

ensure_rcd() {
    echo "[STEP] Verifying rcd..."
    if command -v rcctl >/dev/null 2>&1; then
        echo "[OK] rcctl installed ($(command -v rcctl))"
        return 0
    fi
    echo "[FAIL] rcctl not found on PATH (expected ~/.cargo/bin/rcctl)"
    return 1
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
        echo "[OK] rcctl installed to ~/.cargo/bin/rcctl"
    else
        echo "[WARN] cargo install failed — see output above."
    fi
    return 0
}
