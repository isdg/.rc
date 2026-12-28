#!/usr/bin/env bash
# Module: rcd. On Darwin its launchd job comes with the others (launchd).

source "$RC_BOOT/rcd/rcd.sh"
step install_rcd ensure_rcd

[ "$RC_OS" != darwin ] || return 0

RCD_UNIT="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/rcd.service"

# In a container or a chroot there is no user manager to ask.
_has_user_systemd() { systemctl --user show-environment >/dev/null 2>&1; }

start_rcd() {
    _has_user_systemd || { echo "[SKIP] no systemd user manager"; return 0; }
    systemctl --user daemon-reload &&
        systemctl --user enable --now rcd.service &&
        echo "[OK] rcd.service runs"
}

ensure_rcd_runs() {
    _has_user_systemd || { echo "[SKIP] no systemd user manager"; return 0; }
    if systemctl --user is-active -q rcd.service; then
        echo "[OK] rcd.service runs"
        return 0
    fi
    echo "[FAIL] rcd.service is not running" \
        "(systemctl --user enable --now rcd)"
    return 1
}

stop_rcd() {
    if _has_user_systemd && [ -L "$RCD_UNIT" ]; then
        systemctl --user disable --now rcd.service
    fi
    rm -f "$RCD_UNIT"
}

ensure_no_rcd() {
    if [ -L "$RCD_UNIT" ] ||
        systemctl --user is-active -q rcd.service 2>/dev/null
    then
        echo "[FAIL] rcd.service is there, but the mode is local" \
            "(systemctl --user disable --now rcd)"
        return 1
    fi
    echo "[OK] no rcd.service: the mode is local"
}

if [ "$(_rcd_mode)" = local ]; then
    hook stop_rcd ensure_no_rcd
else
    link .rc/rcd/rcd.service "$RCD_UNIT"
    hook start_rcd ensure_rcd_runs
fi
