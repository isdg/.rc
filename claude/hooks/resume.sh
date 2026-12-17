#!/usr/bin/env bash
# Brings Claude Code sessions back after a tmux-resurrect restore.
#   tag, untag      Claude hooks (SessionStart, SessionEnd): keep the pane's
#                   @claude_session option on the session that runs in it.
#   save FILE       resurrect's post-save-layout: add a claude_session line
#                   per tagged pane to FILE.
#   restore         resurrect's post-restore-all: type, without Enter,
#                   `claude --resume ID` into each restored shell pane.
set -euo pipefail

# The pane's interactive claude leads the foreground process group of the
# pane's tty, however many shells deep; a `claude -p` run from inside it
# does not, and must not retag the pane.
owns_pane() {
    local pane_tty pid=$PPID ppid tpgid tty comm
    pane_tty="$(tmux display -p -t "$TMUX_PANE" '#{pane_tty}')"
    while [ "$pid" -gt 1 ]; do
        read -r ppid tpgid tty comm \
            < <(ps -o ppid=,tpgid=,tty=,comm= -p "$pid") || return 1
        if [ "${comm##*/}" = claude ]; then
            [ "$tpgid" = "$pid" ] && [ "/dev/$tty" = "$pane_tty" ]
            return
        fi
        pid=$ppid
    done
    return 1
}

case "${1:-}" in
    tag | untag)
        [ -n "${TMUX_PANE:-}" ] || exit 0
        id="$(jq -r '.session_id // empty')"
        [ -n "$id" ] || exit 0
        if [ "$1" = tag ]; then
            owns_pane || exit 0
            tmux set -p -t "$TMUX_PANE" @claude_session "$id"
        else
            # /clear ends one session and starts another: only the current
            # tag is removed, whichever hook runs first.
            cur="$(tmux display -p -t "$TMUX_PANE" '#{@claude_session}')"
            [ "$cur" = "$id" ] || exit 0
            tmux set -pu -t "$TMUX_PANE" @claude_session
        fi
        ;;
    save)
        t=$'\t'
        fmt="claude_session$t#{session_name}$t#{window_index}"
        fmt+="$t#{pane_index}$t#{@claude_session}"
        tmux list-panes -a -F "$fmt" | awk -F '\t' '$5 != ""' >> "$2"
        ;;
    restore)
        last="$(tmux show -gv @resurrect-dir)/last"
        [ -f "$last" ] || exit 0
        awk -F '\t' -v OFS='\t' \
            '$1 == "claude_session" { print $2, $3, $4, $5 }' "$last" |
            while IFS=$'\t' read -r session window pane id; do
                [[ "$id" =~ ^[0-9a-f-]+$ ]] || continue
                target="=$session:$window.$pane"
                cmd="$(tmux display -p -t "$target" \
                    '#{pane_current_command}' 2>/dev/null)" || continue
                # A pane that survived the restore may still be running
                # something; typing into it would be input to that program.
                case "${cmd#-}" in
                    zsh | bash | sh | fish) ;;
                    *) continue ;;
                esac
                tmux send-keys -t "$target" -l "claude --resume $id"
            done
        ;;
    *)
        echo "usage: resume.sh tag|untag|save FILE|restore" >&2
        exit 2
        ;;
esac
