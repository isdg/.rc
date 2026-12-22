#!/usr/bin/env bash
# Module: hammerspoon. Darwin only; carries the translation popup.

if [ "$RC_OS" = darwin ]; then
    link darwin/hammerspoon "$HOME/.hammerspoon"
fi
