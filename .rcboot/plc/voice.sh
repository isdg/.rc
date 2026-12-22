#!/usr/bin/env bash
# Component: plc voice — dictation into the palace notes (Darwin)
#
# plc-voice is a plugin of plc, from the same checkout (see plc.sh): it
# records with ffmpeg and hears Russian and English with a model run on this
# machine, which plc/plcrc names. Building it needs cmake.

VOICE_MODEL="$HOME/.local/share/plc/gigaam-v4-e2e-rnnt-Q8_0.gguf"
VOICE_MODEL_REV="442d9ac7b0e71f6db48ad8021600a51bf48509c8"
VOICE_MODEL_URL="https://huggingface.co/handy-computer/gigaam-v4-e2e-rnnt-gguf"
VOICE_MODEL_URL+="/resolve/$VOICE_MODEL_REV/${VOICE_MODEL##*/}"
VOICE_MODEL_SHA="debd6179b9948beba5c60c0944285e577f732610dd50dee1233884e4b46e3e29"

ensure_voice() {
    echo "[STEP] Verifying plc voice..."
    local status=0
    if plc plugin 2>/dev/null | grep -q '^ *voice  *enabled '; then
        echo "[OK] plc voice enabled"
    else
        echo "[FAIL] plc voice is not enabled (run: plc plugin enable voice)"
        status=1
    fi
    if [ -f "$VOICE_MODEL" ]; then
        echo "[OK] speech model at $VOICE_MODEL"
    else
        echo "[FAIL] no speech model at $VOICE_MODEL"
        status=1
    fi
    return "$status"
}

install_voice() {
    echo "[STEP] Installing plc voice..."
    local bin="$HOME/.cargo/bin/plc-voice"

    if ! command -v cargo >/dev/null 2>&1 || [ ! -d "$PLC_SRC/plc-voice" ]
    then
        echo "[WARN] no cargo or no $PLC_SRC/plc-voice. Skipping plc voice."
        return 0
    fi
    if cargo install --path "$PLC_SRC/plc-voice"; then
        "$HOME/.cargo/bin/plc" plugin enable "$bin" \
            || echo "[WARN] plc plugin enable failed — see output above."
    else
        echo "[WARN] cargo install plc-voice failed — see output above."
    fi
    _fetch_voice_model
    return 0
}

# 255 MB, so an existing one is kept, and a download is moved into place only
# once it is whole.
_fetch_voice_model() {
    if [ -f "$VOICE_MODEL" ]; then
        echo "[SKIP] speech model already at $VOICE_MODEL"
        return 0
    fi
    echo "[INFO] Downloading the speech model (255 MB)..."
    local part="$VOICE_MODEL.part"
    if curl -fL --create-dirs -o "$part" "$VOICE_MODEL_URL" \
        && echo "$VOICE_MODEL_SHA  $part" | shasum -a 256 -c - >/dev/null
    then
        mv "$part" "$VOICE_MODEL"
        echo "[OK] speech model at $VOICE_MODEL"
    else
        rm -f "$part"
        echo "[WARN] speech model download failed — run this module again."
    fi
}
