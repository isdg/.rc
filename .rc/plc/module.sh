#!/usr/bin/env bash
# Module: plc.

source "$RC_BOOT/plc/plc.sh"
step install_plc ensure_plc
if [ "$RC_OS" = darwin ]; then
    source "$RC_BOOT/plc/voice.sh"
    step install_voice ensure_voice
fi

link plc/plcrc "$HOME/.plc/.plcrc"
