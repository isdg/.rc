#!/bin/sh
# One step through the jumplist that rc.d/16-jumplist.conf stamps:
#   jumplist.sh back|forward <client> <@seen of the client's window>
#   jumplist.sh session back|forward <client>
# The session form ranks each session by its newest stamp and lands on its
# active window, so it walks sessions in the order they were last used.
set -eu

scope=window
[ "$1" = session ] && { scope=session; shift; }
dir="$1" client="$2"

if [ "$scope" = window ]; then
    cur="$3"
    rows="$(tmux list-windows -a -F '#{window_id} #{@seen}')"
else
    here="$(tmux display -c "$client" -p '#{session_id}')"
    # One line per session: its id, active window and newest stamp.
    all="$(tmux list-windows -a \
        -F '#{session_id} #{window_active} #{window_id} #{@seen}' |
        awk '$2 == 1 { win[$1] = $3 }
            NF == 4 && (!($1 in top) || $4 + 0 > top[$1]) { top[$1] = $4 + 0 }
            END { for (s in win) print s, win[s], top[s] }')"
    cur="$(printf '%s\n' "$all" | awk -v s="$here" '$1 == s { print $3 }')"
    rows="$(printf '%s\n' "$all" | awk '{ print $2, $3 }')"
fi

# The nearest stamp below the current one going back, above it going forward.
# An unstamped current window sits past the newest, so back takes the newest.
target="$(printf '%s\n' "$rows" |
    awk -v dir="$dir" -v cur="$cur" '
        NF < 2 { next }
        dir == "back" && (cur == "" || $2 < cur + 0) &&
            (id == "" || $2 > best) { best = $2 + 0; id = $1 }
        dir == "forward" && cur != "" && $2 > cur + 0 &&
            (id == "" || $2 < best) { best = $2 + 0; id = $1 }
        END { print id }')"

if [ -z "$target" ]; then
    case "$dir" in
        back) end=oldest ;;
        *) end=newest ;;
    esac
    tmux display-message -c "$client" "jumplist: at the $end $scope"
    exit 0
fi

tmux set -g @jnav "$target" \; switch-client -c "$client" -t "$target"
