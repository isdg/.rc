#!/usr/bin/env bash
# Module: bt — Bluetooth power and connections from the shell, built from
# darwin/bluetooth/ with swiftc. Linux has bluetoothctl.

[ "$RC_OS" = darwin ] || return 0

BT_BIN="$HOME/.local/bin/bt"

_bt_stale() {
    local f
    [ -x "$BT_BIN" ] || return 0
    for f in "$DOTFILES_DIR"/darwin/bluetooth/*.swift; do
        [ "$f" -nt "$BT_BIN" ] && return 0
    done
    return 1
}

ensure_bt() {
    if _bt_stale; then
        echo "[FAIL] bt missing or older than darwin/bluetooth/"
        return 1
    fi
    echo "[OK] bt installed"
}

install_bt() {
    if ! command -v swiftc > /dev/null 2>&1; then
        echo "[SKIP] swiftc not found (xcode-select --install)"
        return 0
    fi
    _bt_stale || { echo "[OK] bt up to date"; return 0; }
    if "$DOTFILES_DIR/darwin/bluetooth/build.sh"; then
        echo "[OK] Built bt"
    else
        echo "[FAIL] Could not build bt"
        return 1
    fi
}
hook install_bt ensure_bt
