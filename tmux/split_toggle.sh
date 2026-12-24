#!/bin/sh
# Splits the last window in beside this one, or takes it out again:
#   split_toggle.sh <client> <pane>
# Focus stays on <pane>. Panes stand in the order of their windows, and a
# pulled pane carries who pulled it in @pulled and its window's name in
# @pulled-name, both void once the two no longer share a window.
set -eu

client="$1" pane="$2"

get() { tmux display -p -t "$1" "$2"; }

session="$(get "$pane" '#{session_id}')"
window="$session:$(get "$pane" '#{window_id}')"

if [ "$(get "$pane" '#{window_panes}')" -eq 1 ]; then
    if ! last="$(tmux list-panes -t "$session:!" \
        -f '#{pane_active}' -F '#{pane_id}' 2>/dev/null)"; then
        tmux display -c "$client" "no last window to split in"
        exit
    fi
    # A window that outlives the pull keeps its name, as does tmux's own
    # automatic one.
    keeps='#{||:#{automatic-rename},#{!=:#{window_panes},1}}'
    name="$(get "$last" "#{?$keeps,,#{window_name}}")"
    before=
    [ "$(get "$last" '#{window_index}')" -lt \
        "$(get "$pane" '#{window_index}')" ] && before=-b
    tmux join-pane -dh $before -s "$last" -t "$pane" \; \
        set -p -t "$pane" -u @pulled \; \
        set -p -t "$last" @pulled "$pane" \; \
        set -p -t "$last" @pulled-name "$name"
    exit
fi

# Of two panes the pulled one leaves, so the window keeps its name whichever
# has the focus. Of more, the focused one.
out="$pane"
if [ "$(get "$pane" '#{window_panes}')" -eq 2 ]; then
    pulled="$(tmux list-panes -t "$pane" \
        -f "#{==:#{@pulled},$pane}" -F '#{pane_id}')"
    out="${pulled:-$pane}"
fi

side=-a
[ "$(tmux list-panes -t "$pane" -F '#{pane_id}' | head -n 1)" = "$out" ] &&
    side=-b
name=
by="$(get "$out" '#{@pulled}')"
if tmux list-panes -t "$pane" -F '#{pane_id}' | grep -qxF -- "${by:-none}"
then
    name="$(get "$out" '#{@pulled-name}')"
fi
# Not break-pane -d: the window has to be visited to be the last one, which
# is where the next toggle looks.
tmux break-pane $side ${name:+-n "$name"} -s "$out" -t "$window" \; \
    set -p -t "$out" -u @pulled \; set -p -t "$out" -u @pulled-name
[ "$out" = "$pane" ] || tmux select-window -t "$window"
