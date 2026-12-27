#!/usr/bin/env bash
# Module: the launchd jobs in darwin/launchd (Darwin only), linked into
# ~/Library/LaunchAgents and loaded, so each runs at every login.

[ "$RC_OS" = darwin ] || return 0

# Every job of this machine: rcd's only where it may run.
_launchd_plists() {
    local plist
    for plist in "$DOTFILES_DIR"/darwin/launchd/com.local.*.plist; do
        case "$plist" in
            */com.local.rcd.plist) [ "$(_rcd_mode)" != local ] || continue ;;
        esac
        echo "$plist"
    done
}

while read -r plist; do
    link "darwin/launchd/${plist##*/}" \
        "$HOME/Library/LaunchAgents/${plist##*/}"
done < <(_launchd_plists)

_launchd_loaded() { launchctl print "gui/$(id -u)/$1" > /dev/null 2>&1; }

_launchd_unwanted_rcd() {
    [ "$(_rcd_mode)" = local ] || return 1
    _launchd_loaded com.local.rcd ||
        [ -L "$HOME/Library/LaunchAgents/com.local.rcd.plist" ]
}

# Loading runs the job at once (RunAtLoad), so only a job that is not loaded
# or whose link moved is loaded again; after editing a plist, agents.sh load.
load_launchd_jobs() {
    local plist label agents="$DOTFILES_DIR/darwin/launchd/agents.sh"
    while read -r plist; do
        label="$(basename "$plist" .plist)"
        if _link_changed "darwin/launchd/$label.plist" \
            || ! _launchd_loaded "$label"
        then
            "$agents" load "${label#com.local.}"
        fi
    done < <(_launchd_plists)
    # the link alone would load it at the next login
    if _launchd_unwanted_rcd; then
        "$agents" unload rcd
    fi
}

ensure_launchd_jobs() {
    local plist label rc=0
    while read -r plist; do
        label="$(basename "$plist" .plist)"
        if _launchd_loaded "$label"; then
            echo "[OK] $label loaded"
        else
            echo "[FAIL] $label not loaded" \
                "(darwin/launchd/agents.sh load ${label#com.local.})"
            rc=1
        fi
    done < <(_launchd_plists)
    if _launchd_unwanted_rcd; then
        echo "[FAIL] com.local.rcd is there, but the mode is local" \
            "(darwin/launchd/agents.sh unload rcd)"
        rc=1
    fi
    return $rc
}
hook load_launchd_jobs ensure_launchd_jobs
