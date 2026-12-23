#!/bin/sh
# The tmux servers on this machine, and a move between them:
#   servers.sh list                        name, sessions, clients per server
#   servers.sh pick <client> <socket>      a popup on the client to choose in
#   servers.sh choose <client> <socket>    fzf over the others, then move
#   servers.sh preview <name>              its sessions, over the newest pane
#   servers.sh move <client> <socket> <name>
#   servers.sh last <client> <socket>      back to the server it came from
# switch-client cannot leave its server, so move detaches the client with -E,
# which runs a client of the other server in the same terminal.
set -eu

dir="${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)"

# $1 as one sh word, for the command strings tmux hands to a shell.
quote() { printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"; }

list() {
    for sock in "$dir"/*; do
        [ -S "$sock" ] || continue
        # A server killed by a signal leaves its socket behind, answering none.
        sessions="$(tmux -S "$sock" list-sessions -F x 2>/dev/null)" ||
            continue
        clients="$(tmux -S "$sock" list-clients -F x 2>/dev/null)" || true
        printf '%s\t%s sessions\t%s clients\n' "${sock##*/}" \
            "$(printf '%s' "$sessions" | grep -c x)" \
            "$(printf '%s' "$clients" | grep -c x || true)"
    done
}

others() { list | awk -F '\t' -v here="${1##*/}" '$1 != here'; }

# Server $1's sessions, latest activity first, each led by its activity and
# id. move lands on the first, so preview shows the session it opens.
sessions() {
    fmt='#{session_activity} #{session_id} #{session_name}'
    fmt="$fmt  #{session_windows} windows#{?session_attached,  attached,}"
    tmux -S "$dir/$1" list-sessions -F "$fmt" | sort -rn
}

newest() { sessions "$1" | awk 'NR == 1 { print $2 }'; }

move() {
    client="$1" here="$2" name="$3"
    sock="$(quote "$dir/$name")" target="$(quote "$(newest "$name")")"
    # The client's name is its terminal's, so it is the same on both servers.
    tmux -S "$dir/$name" set -g "@last_server_$client" "${here##*/}"
    tmux -S "$here" detach-client -t "$client" \
        -E "exec tmux -S $sock attach -t $target"
}

pick() {
    client="$1" here="$2"
    if [ -z "$(others "$here")" ]; then
        tmux -S "$here" display-message -c "$client" \
            "servers: no other tmux server"
        exit 0
    fi
    # The popup passes on choose's status, and a move ends it by hangup
    # (129) as the client detaches: that one is the success.
    tmux -S "$here" display-popup -c "$client" -E -w 100% -h 100% \
        "sh $(quote "$0") choose $(quote "$client") $(quote "$here")" ||
        [ $? -eq 129 ]
}

last() {
    client="$1" here="$2"
    name="$(tmux -S "$here" show -gqv "@last_server_$client")"
    if [ -n "$name" ] && tmux -S "$dir/$name" has-session 2>/dev/null; then
        move "$client" "$here" "$name"
    else
        pick "$client" "$here"
    fi
}

preview() {
    sessions "$1" | cut -d ' ' -f 3-
    echo
    tmux -S "$dir/$1" capture-pane -ep -t "$(newest "$1")"
}

choose() {
    client="$1" here="$2"
    name="$(others "$here" | fzf --prompt='server > ' \
        --delimiter='\t' --nth=1 --accept-nth=1 \
        --preview "sh $(quote "$0") preview {1}" \
        --preview-window=down,70%)" || exit 0
    move "$client" "$here" "$name"
}

cmd="$1"
shift
"$cmd" "$@"
