#!/usr/bin/env bash
# Renders banner.zsh in mini mode under a fixed mascot and info lines, and
# checks the two lines it draws; then the real info lines of a local login.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

LC_ALL="$(locale -a | grep -i -E '^(en_US|C)\.utf-?8$' | sed -n 1p)"
export LC_ALL HOME="$tmp"
unset SSH_CONNECTION SSH_TTY SUDO_USER _BANNER_T0

render() {
    BANNER_MODE="$1" zsh -f -c '
        source "$1/zsh/banner.zsh"
        BANNER_LOG_FUNCS=( fake_shell fake_log )
        fake_shell() {
            _banner_rc=9.9.9 _banner_ms=42 _banner_date="Mon 01 Jan"
            banner_info ".rc (v9.9.9) · 42 ms · local"
        }
        fake_log() { banner_log "a log line" }
        _banner_mascot=( "      v qB" "tape" "δ(qB,0)=⟨A,1,L⟩" )
        _banner_head=$2
        _banner_info_lines=( "%B%n%b@box" "Mon 01 Jan" )
        _banner_session=local
        cd ~ && banner_render
    ' _ "$repo" "${2-}" | sed $'s/\e\\[[0-9;]*m//g'
}

fail=0
check() {
    if [[ "$2" == "$3" ]]; then
        echo "ok   $1"
    else
        printf 'FAIL %s\n  want: %q\n  got:  %q\n' "$1" "$3" "$2"
        fail=1
    fi
}

user="$(id -un)"
want=$'\n'"  v qB  δ(qB,0)=⟨A,1,L⟩  $user@box"$'\n'
want+=$'                         .rc (v9.9.9) · 42 ms · local\n'
want+=$'                         Mon 01 Jan\n'
check "mini nologs: head, δ, identity, version, time and kind" \
    "$(render 'mini nologs')"$'\n' "$want"

check "mini beats full" "$(render 'full mini nologs')"$'\n' "$want"

want+=$'\n    % a log line\n'
check "mini alone keeps the logs" "$(render mini)"$'\n' "$want"

# the trailing . keeps the blank line that $(...) would strip
want="v qB  .rc (v9.9.9) · $user@box · 42 ms"
want+=$'\n      Mon 01 Jan'$'\n\n.'
check "tiny nologs: head, version, identity, time; no blank above" \
    "$(render 'tiny nologs'; echo .)" "$want"

check "tiny beats mini and full" \
    "$(render 'tiny mini full nologs'; echo .)" "$want"

want="v qB  .rc (v9.9.9) · $user@box · 42 ms"
want+=$'\n      Mon 01 Jan'
want+=$'\n\n    % a log line\n\n.'
check "tiny alone keeps the logs, no blank above" \
    "$(render tiny; echo .)" "$want"

want="v (qB,0)  .rc (v9.9.9) · $user@box · 42 ms"
want+=$'\n          Mon 01 Jan'$'\n\n.'
check "tiny: the head with its symbol, when the mascot names one" \
    "$(render 'tiny nologs' 'v (qB,0)'; echo .)" "$want"

want="%_  .rc (v9.9.9) · $user@box · 42 ms"
want+=$'\n    Mon 01 Jan'$'\n\n.'
check "tiny nomascot: %_ for the head" \
    "$(render 'tiny nomascot nologs'; echo .)" "$want"

check "unset: tiny nomascot nologs" "$(render ''; echo .)" "$want"

want="%_  .rc (v9.9.9) · $user@box · 42 ms"
want+=$'\n    Mon 01 Jan'
want+=$'\n\n    % a log line\n\n.'
check "tiny nomascot keeps the logs" \
    "$(render 'tiny nomascot'; echo .)" "$want"

want=$'\n'"  %_  $user@box"$'\n'
want+=$'      .rc (v9.9.9) · 42 ms · local\n'
want+=$'      Mon 01 Jan\n'
check "mini nomascot: %_ for the head and its δ" \
    "$(render 'mini nomascot nologs')"$'\n' "$want"

want=$'\n'"  %_  $user@box"$'\n'"      Mon 01 Jan"$'\n'
want+=$'      .rc (v9.9.9) · 42 ms · local\n'
check "nomascot: %_ beside the info lines" \
    "$(render 'nomascot nologs')"$'\n' "$want"

week="$(zsh -f -c '
    source "$1/zsh/banner.zsh"
    for d in {1..7}; do
        __isg::beaver_mascot $d
        print -r -- "$_banner_head|$_banner_mascot[1]|$_banner_mascot[3]"
    done
' _ "$repo")"
want='v (qA,0)|      v qA|┄┤0│0│0│0│0├┄
v (qB,0)|      v qB|┄┤0│1│0│0│0├┄
v (qA,1)|      v qA|┄┤0│0│1│1│0├┄
v (qC,0)|      v qC|┄┤0│0│0│1│1├┄
v (qB,1)|      v qB|┄┤0│1│1│1│1├┄
v (qC,1)|      v qC|┄┤1│1│1│1│1├┄
v HALT|      v HALT|┄┤1│1│1│1│0├┄'
check "week: one δ row a day, the head over the middle cell" \
    "$week" "$want"

info() {
    ISGRC="$1" zsh -f -c '
        source "$1/zsh/banner.zsh"
        info_shell
        info_date
        print -rl -- "${_banner_info_lines[@]}"
    ' _ "$repo"
}
host="$(zsh -f -c 'print -r -- ${HOST%%.*}')"
mkdir "$tmp/rc"
echo 9.9.9 > "$tmp/rc/VERSION"
want="%B%n%b@$host"$'\n'".rc %F{244}(v9.9.9)%f · local"$'\n'
want+="%D{%a %d %b %Y %H:%M:%S}"
check "local: user@host, version and kind on the shell line, the date" \
    "$(info "$tmp/rc")" "$want"

want="%B%n%b@$host"$'\n'"local"$'\n'"%D{%a %d %b %Y %H:%M:%S}"
check "no VERSION: the shell line drops the version" \
    "$(info "$tmp")" "$want"

# line 4 is the date, left out so a minute turning over can't fail the test
redraw="$(ISGRC="$tmp/rc" BANNER_MODE=tiny zsh -f -c '
    mkdir -p $ISGRC/zsh && cp "$1/zsh/banner.zsh" $ISGRC/zsh/
    source $ISGRC/zsh/banner.zsh
    zmodload zsh/datetime; typeset -gF _BANNER_T0=$EPOCHREALTIME
    rcbanner nomascot nologs
    print -r -- "mode $BANNER_MODE"
' _ "$repo" | sed -e $'s/\e\\[[0-9;]*m//g' -e 4d)"
want=$'\n'"  %_  $user@$host"$'\n'"      .rc (v9.9.9) · local"$'\n\n'"mode tiny"
check "rcbanner: redraws in the modes given, leaves BANNER_MODE" \
    "$redraw" "$want"

rcs_modes() {
    BANNER_MODE="$1" zsh -f -c '
        source "$1/zsh/banner.zsh"
        rcbanner() { print -r -- "[$*]" }
        rcs
    ' _ "$repo"
}
check "rcs: BANNER_MODE's words, nologs dropped" \
    "$(rcs_modes 'mini nologs')" "[mini]"
check "rcs: unset BANNER_MODE redraws tiny nomascot" \
    "$(rcs_modes '')" "[tiny nomascot]"
check "rcs: nologs alone redraws the full banner" "$(rcs_modes nologs)" "[]"

redraw_week() {
    ISGRC="$tmp/rc" zsh -f -c '
        mkdir -p $ISGRC/zsh && cp "$1/zsh/banner.zsh" $ISGRC/zsh/
        source $ISGRC/zsh/banner.zsh
        zmodload zsh/datetime; typeset -gF _BANNER_T0=$EPOCHREALTIME
        _banner_ms=42
        rcbanner "${@:2}"
    ' _ "$repo" "$@" | sed $'s/\e\\[[0-9;]*m//g'
}

want=""
for day in '(qA,0) Mon' '(qB,0) Tue' '(qA,1) Wed' '(qC,0) Thu' \
    '(qB,1) Fri' '(qC,1) Sat' 'HALT Sun'; do
    want+="v ${day% *}  .rc (v9.9.9) · $user@$host · 42 ms"
    want+=$'\n'"${day#* }"$'\n\n'
done
check "rcbanner week: a frame a day, Monday to Sunday, the startup time" \
    "$(redraw_week week tiny nologs |
        sed -E 's/^ +([A-Z][a-z]{2}) .*/\1/'; echo .)" \
    "$want."

dated="$(redraw_week tiny nomascot nologs |
    grep -c -E '^    [A-Z][a-z]{2} .* [0-9]{4} [0-9]{2}(:[0-9]{2}){2}$')"
check "tiny: the date and time under the .rc line" "$dated" 1

# the date and weekday of each frame, from the line nomascot puts it on
dates="$(redraw_week nomascot week | sed -n 's/^      \(.*\) ..:..:..$/\1/p')"
want="$(zsh -f -c '
    zmodload zsh/datetime
    strftime -s dow %u $EPOCHSECONDS; strftime -s hour %H $EPOCHSECONDS
    for d in {1..7}; do
        strftime "%a %d %b %Y" \
            $(( EPOCHSECONDS + (d - dow) * 86400 + (12 - hour) * 3600 ))
    done
')"
check "rcbanner week: each frame dated its day of this week" "$dates" "$want"

kind="$(SUDO_USER=root zsh -f -c '
    source "$1/zsh/banner.zsh"
    _banner_sudo_origin() { }
    banner_session_info
' _ "$repo")"
check "sudo on a local box: via, no kind" "$kind" "via root"

net() {
    SSH_CONNECTION="$1" zsh -f -c '
        source "$1/zsh/banner.zsh"
        banner_net_info; banner_session_info
    ' _ "$repo"
}
check "ssh over vsock: no addresses, kind ssh" \
    "$(net 'UNKNOWN 65535 UNKNOWN 65535')" "ssh"
check "ssh over tcp: both addresses" \
    "$(net '10.0.0.2 51000 10.0.0.1 22' | head -1)" \
    "10.0.0.1 · ssh from 10.0.0.2"

mkdir -p "$tmp/bin"
cat > "$tmp/bin/orchbus" <<'EOF'
#!/bin/sh
echo "called" >> "$(dirname "$0")/calls"
echo "$ORCHBUS_JSON"
EOF
chmod +x "$tmp/bin/orchbus"

claude_log() {
    ORCHBUS_JSON="$2" BANNER_MODE="$1" PATH="$tmp/bin:$PATH" TMUX= zsh -f -c '
        source "$1/zsh/banner.zsh"
        log_claude
        print -rl -- "${_banner_log_lines[@]}"
    ' _ "$repo"
}

pane() { printf '{"agent":"%s","window":"%s","glyph":"%s","topic":"a, }"}' \
    "$1" "$2" "$3"; }
json="[$(pane CC rc/main:1 '[!]'),$(pane CC 'my box:4' '[=]'),"
json+="$(pane CC rc/main:2 '[*]'),$(pane CX rc/main:3 '[.]'),"
json+="$(pane CC 'my box:5' '[!]')]"
check "claude: Claude Code panes by state, worst first, on their server" \
    "$(claude_log tiny "$json")" "cc · [!] 2  [*] 1  [=] 1 · default"

want=$'cc · [!] 2  [*] 1  [=] 1 · default\ncc · [!] 1  [*] 1        · rc/main'
want+=$'\ncc · [!] 1  [=] 1        · my box'
check "claude long: then a line per session" \
    "$(claude_log 'tiny long' "$json")" "$want"

check "claude: no panes, no line" "$(claude_log tiny '[]')" ""

rm -f "$tmp/bin/calls"
claude_log 'tiny nologs' "$json" >/dev/null
claude_log off "$json" >/dev/null
check "claude: orchbus not run when no log is shown" \
    "$([[ -e $tmp/bin/calls ]] && echo called)" ""

cat > "$tmp/bin/tmux" <<'EOF'
#!/bin/sh
echo "called" >> "$(dirname "$0")/tmux-calls"
echo "1 rc"
EOF
chmod +x "$tmp/bin/tmux"
mkdir -p "$tmp/sockets/tmux-$(id -u)"
zsh -f -c 'zmodload zsh/net/socket; zsocket -l "$1"' _ \
    "$tmp/sockets/tmux-$(id -u)/a"

tmux_log() {
    BANNER_MODE="$1" PATH="$tmp/bin:$PATH" TMUX= \
        TMUX_TMPDIR="$tmp/sockets" zsh -f -c '
        source "$1/zsh/banner.zsh"
        log_tmux
        print -rl -- "${_banner_log_lines[@]}"
    ' _ "$repo"
}
check "tmux: a server with its attached session" \
    "$(tmux_log tiny)" "tm · a:1 (rc*)"

rm -f "$tmp/bin/tmux-calls"
tmux_log 'tiny nologs' >/dev/null
tmux_log off >/dev/null
check "tmux: not run when no log is shown" \
    "$([[ -e $tmp/bin/tmux-calls ]] && echo called)" ""

pr_log() {
    BANNER_MODE="$1" XDG_CACHE_HOME="$tmp/cache" zsh -f -c '
        source "$1/zsh/banner.zsh"
        log_pr
        print -rl -- "${_banner_log_lines[@]}"
    ' _ "$repo"
}

check "pr: no cache, no line" "$(pr_log full)" ""

mkdir -p "$tmp/cache/zsh"
printf 'o/%s\t%s\n' a '[✓]' long-name '[!]' a '[✓]' a '[c]' long-name '[!]' \
    > "$tmp/cache/zsh/pr"
check "pr: counts worst first, with the list's age" \
    "$(pr_log full)" "pr · [!] 2  [c] 1  [✓] 2 · 0m"

want=$'pr · [c] 1  [✓] 2 · a · 0m\npr · [!] 2        · long-name'
check "pr long: a line per repo, as pr sorts them, the age on the first" \
    "$(pr_log 'full long')" "$want"

printf '%s\n' '[✓]' '[!]' > "$tmp/cache/zsh/pr"
check "pr: a cache from before repos were saved shows nothing" \
    "$(pr_log full)" ""

check "pr: no line when no log is shown" "$(pr_log 'tiny nologs')" ""

aligned="$(BANNER_MODE='tiny nomascot' zsh -f -c '
    source "$1/zsh/banner.zsh"
    BANNER_LOG_FUNCS=( fake_logs )
    fake_logs() {
        banner_log "tm · a:1"
        banner_log "ssh · k · loaded"
        banner_log "Identity added: x · y"
        banner_log "100%"
    }
    banner_render
' _ "$repo" | sed -e $'s/\e\\[[0-9;]*m//g' -e 1,2d)"
want=$'    % tm  · a:1\n    % ssh · k · loaded'
want+=$'\n    % Identity added: x · y\n    % 100%'
check "logs: one-word labels padded so the dots line up" "$aligned" "$want"

exit "$fail"
