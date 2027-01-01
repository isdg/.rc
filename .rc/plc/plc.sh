#!/usr/bin/env bash
# Component: plc — palace notes manager binaries (shared)
#
# Clones the plc repo if needed and installs its binaries via cargo into
# ~/.cargo/bin: plc, which the zsh palace wrappers (zsh/palace.zsh) call,
# and plc-lsp, which nvim starts on vault notes (nvim/lua/plugins/lsp.lua).
# Then plc's plugins, each enabled once built: ledger (lr for short), graph,
# which nvim draws (nvim/lua/palace_graph.lua), orphans, random, which rn
# and rb pick a note with, bar, which dd, ww and nn type shots in, and
# earth. Last the kinds of note of plc-isg, a repo of files plc reads: isg,
# murmur, todo and top.

PLC_REPO="https://github.com/isdg/plc.git"
PLC_SRC="$HOME/plc"
PLC_BINS=(plc plc-lsp)
PLC_PLUGINS=(ledger graph orphans random bar earth)
PLC_KINDS_REPO="https://github.com/isdg/plc-isg.git"
PLC_KINDS_SRC="$HOME/plc-isg"
PLC_KINDS=(isg murmur todo top)

ensure_plc() {
    echo "[STEP] Verifying plc..."
    local bin status=0
    for bin in "${PLC_BINS[@]}"; do
        if command -v "$bin" >/dev/null 2>&1; then
            echo "[OK] $bin installed ($(command -v "$bin"))"
        else
            echo "[FAIL] $bin not found on PATH (expected ~/.cargo/bin/$bin)"
            status=1
        fi
    done
    local name plugins
    plugins="$(plc plugin 2>/dev/null)"
    for name in "${PLC_PLUGINS[@]}" lr "${PLC_KINDS[@]}"; do
        if grep -q "^ *$name  *enabled " <<< "$plugins"; then
            echo "[OK] plc $name enabled"
        else
            echo "[FAIL] plc $name is not enabled (see plc plugin)"
            status=1
        fi
    done
    return "$status"
}

# Clone repo $1 into $2, or pull it there. Fails only with no checkout: one
# that can't be pulled is used as it is.
_fetch_plc() {
    if [ ! -d "$2/.git" ]; then
        echo "[INFO] Cloning $1 into $2..."
        git clone "$1" "$2"
    else
        echo "[INFO] $2 already present — pulling latest..."
        git -C "$2" pull --ff-only \
            || echo "[WARN] git pull failed — using $2 as it is."
    fi
}

install_plc() {
    echo "[STEP] Installing plc..."

    if ! command -v cargo >/dev/null 2>&1; then
        echo "[WARN] cargo not found — install rust first (Brewfile: brew \"rust\"). Skipping plc."
        return 0
    fi

    _fetch_plc "$PLC_REPO" "$PLC_SRC" || {
        echo "[WARN] git clone failed — skipping plc."
        return 0
    }

    _export_buildable_sdk

    local bin
    for bin in "${PLC_BINS[@]}"; do
        echo "[INFO] cargo install --path $PLC_SRC/$bin..."
        if cargo install --path "$PLC_SRC/$bin"; then
            echo "[OK] $bin installed to ~/.cargo/bin/$bin"
        else
            echo "[WARN] cargo install $bin failed — see output above."
        fi
    done

    local name plc="$HOME/.cargo/bin/plc"
    for name in "${PLC_PLUGINS[@]}"; do
        echo "[INFO] cargo install --path $PLC_SRC/plc-$name..."
        cargo install --path "$PLC_SRC/plc-$name" \
            && "$plc" plugin enable "$HOME/.cargo/bin/plc-$name" \
            || echo "[WARN] plc $name not installed — see output above."
    done
    "$plc" plugin enable "$HOME/.cargo/bin/plc-ledger" --as lr \
        || echo "[WARN] plc lr not enabled — see output above."

    _fetch_plc "$PLC_KINDS_REPO" "$PLC_KINDS_SRC" || {
        echo "[WARN] git clone failed — no plc ${PLC_KINDS[*]}."
        return 0
    }
    for name in "${PLC_KINDS[@]}"; do
        "$plc" plugin enable "$PLC_KINDS_SRC/kinds/$name.kind" \
            || echo "[WARN] plc $name not enabled — see output above."
    done
    return 0
}
