#!/usr/bin/env bash
# Renders banner.zsh in each mode under a fixed mascot and info lines, then
# checks the real info lines, by kind of login, and the logs.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

LC_ALL="$(locale -a | grep -i -E '^(en_US|C)\.utf-?8$' | sed -n 1p)"
export LC_ALL HOME="$tmp"
unset SSH_CONNECTION SSH_TTY SUDO_USER _BANNER_T0

render() {
    BANNER_MODE="$1" USER="${3-someone}" zsh -f -c '
        setopt prompt_subst
        source "$1/zsh/banner.zsh"
        BANNER_LOG_FUNCS=( fake_info info_date fake_log )
        fake_info() { banner_info "SYSTEM"; banner_info ".rc" "42 ms" }
        fake_log() { banner_log "a log line" }
        _banner_mascot=( "      v qB" "tape" "δ(qB,0)=⟨A,1,L⟩" )
        _banner_head=$2
        banner_render
    ' _ "$repo" "${2-}" | sed -E $'s/\e\\[[0-9;]*m//g
        s/[A-Z][a-z]{2} [0-9]{2} [A-Z][a-z]{2} [0-9]{4} [0-9]{2}:[0-9]{2}$/DATE/'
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

want=$'\n  v qB  δ(qB,0)=⟨A,1,L⟩  SYSTEM\n'
want+=$'                         .rc 42 ms\n'
check "mini nologs: head, δ and the info lines, undated" \
    "$(render 'mini nologs')"$'\n' "$want"

check "mini beats full" "$(render 'full mini nologs')"$'\n' "$want"

want+=$'\n    $ a log line\n'
check "mini alone keeps the logs" "$(render mini)"$'\n' "$want"

# the trailing . keeps the blank line that $(...) would strip
want=$'v qB  SYSTEM\n      .rc 42 ms\n\n.'
check "tiny nologs: head and the info lines; no blank above" \
    "$(render 'tiny nologs'; echo .)" "$want"

check "tiny beats mini and full" \
    "$(render 'tiny mini full nologs'; echo .)" "$want"

want=$'v qB  SYSTEM\n      .rc 42 ms\n\n    $ a log line\n\n.'
check "tiny alone keeps the logs, no blank above" \
    "$(render tiny; echo .)" "$want"

want=$'v (qB,0)  SYSTEM\n          .rc 42 ms\n\n.'
check "tiny: the head with its symbol, when the mascot names one" \
    "$(render 'tiny nologs' 'v (qB,0)'; echo .)" "$want"

want=$'$_  SYSTEM\n    .rc 42 ms\n\n.'
check "tiny nomascot: \$_ for the head" \
    "$(render 'tiny nomascot nologs'; echo .)" "$want"

check "unset: tiny nomascot nologs" "$(render ''; echo .)" "$want"

check "root: #_ for the head" \
    "$(render 'tiny nomascot nologs' '' root; echo .)" "${want/\$_/#_}"

want=$'$_  SYSTEM\n    .rc 42 ms\n\n    $ a log line\n\n.'
check "tiny nomascot keeps the logs" \
    "$(render 'tiny nomascot'; echo .)" "$want"

want=$'\n  $_  SYSTEM\n      .rc 42 ms\n'
check "mini nomascot: \$_ for the head and its δ" \
    "$(render 'mini nomascot nologs')"$'\n' "$want"

check "nomascot: \$_ beside the info lines, dated" \
    "$(render 'nomascot nologs')"$'\n' "$want"$'      DATE\n'

check "full: the info lines beside the mascot, dated" \
    "$(render 'full nologs' | sed -E 's/^.{21}//' | sed '/^ *$/d')" \
    $'SYSTEM\n.rc 42 ms\nDATE'

check "off: nothing" "$(render off; echo .)" "."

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
        BANNER_LOG_FUNCS=( info_system info_shell info_origin info_date )
        zmodload zsh/datetime
        [[ -n $2 ]] && _banner_startup_ms=$2
        BANNER_MODE="tiny nomascot nologs" banner_render
    ' _ "$repo" "${2-}" | sed $'s/\e\\[[0-9;]*m//g'
}
system="$(uname -sr) ($(id -un)@$(zsh -f -c 'print -P %m'))"
mkdir "$tmp/rc"
echo 9.9.9 > "$tmp/rc/VERSION"
# off a terminal, as in CI, there is no tty to name
got="$(info "$tmp/rc" 42 | sed -E 's/ \((tty|pts)[^)]*\)$//')"
check "local: the system and user@host, version and time, no origin" \
    "$got" "\$_  $system"$'\n    .rc 9.9.9 42 ms'

# timed <mode>: the time shown when a log func after info_shell takes 200 ms
timed() {
    BANNER_MODE="$1" zsh -f -c '
        source "$1/zsh/banner.zsh"
        zmodload zsh/datetime; typeset -gF _BANNER_T0=$EPOCHREALTIME
        log_slow() { sleep 0.2 }
        BANNER_LOG_FUNCS=( info_shell log_slow )
        banner_render
    ' _ "$repo" | sed -nE 's/.*\.rc.* ([0-9]+) ms.*/\1/p'
}
for mode in full 'tiny nomascot nologs'; do
    ms="$(timed "$mode")"
    check "$mode: the time counts the log funcs" \
        "$((${ms:-0} >= 200))" 1
done

# .zshrc's clock: a .zshenv that takes 300 ms counts, until a re-source
mkdir "$tmp/clock"
echo 'sleep 0.3' > "$tmp/clock/.zshenv"
got="$(HOME="$tmp/clock" ZDOTDIR="$tmp/clock" zsh -c '
    source "$1/zsh/.zshrc" >/dev/null 2>&1
    first=$_BANNER_T0 now=$EPOCHREALTIME
    print "$(( now - first >= 0.3 )) ${(t)SECONDS}"
    source "$1/zsh/.zshrc" >/dev/null 2>&1
    print "$(( _BANNER_T0 >= now )) ${(t)SECONDS}"
' _ "$repo")"
check "the clock starts with the shell, a re-source restarts it" \
    "$got" $'1 integer-special\n1 integer-special'

check "no VERSION, no time: the bare .rc" \
    "$(info "$tmp" | sed -n 2p)" "    .rc"

redraw="$(ISGRC="$tmp/rc" BANNER_MODE=tiny zsh -f -c '
    mkdir -p $ISGRC/zsh && cp "$1/zsh/banner.zsh" $ISGRC/zsh/
    source $ISGRC/zsh/banner.zsh
    rcbanner nomascot nologs
    print -r -- "mode $BANNER_MODE"
' _ "$repo" | sed -e $'s/\e\\[[0-9;]*m//g' -e 's/ (tty[^)]*)$//' \
    -e 's/ (pts[^)]*)$//' -e 's/20[0-9][0-9] ..:..$/DATE/')"
want=$'\n'"  \$_  $system"$'\n      .rc 9.9.9\n'
want+="      $(LC_ALL=C date '+%a %d %b') DATE"$'\n\nmode tiny'
check "rcbanner: redraws in the modes given, leaves BANNER_MODE" \
    "$redraw" "$want"

rcs_modes() {
    BANNER_MODE="$1" zsh -f -c '
        source "$1/zsh/banner.zsh"
        rcbanner() { print -r -- "[$*]" }
        rcs ${=2}
    ' _ "$repo" "${2-}"
}
check "rcs: BANNER_MODE's words, nologs dropped" \
    "$(rcs_modes 'mini nologs')" "[mini]"
check "rcs: unset BANNER_MODE redraws tiny nomascot" \
    "$(rcs_modes '')" "[tiny nomascot]"
check "rcs: nologs alone redraws the full banner" "$(rcs_modes nologs)" "[]"
check "rcs long: BANNER_MODE's words, with long logs" \
    "$(rcs_modes 'tiny nologs' long)" "[tiny long]"
check "rcs long: replaces a configured short" \
    "$(rcs_modes 'tiny logs short' long)" "[tiny logs long]"
check "rcs: a configured long is kept" "$(rcs_modes 'tiny long')" "[tiny long]"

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
for head in '(qA,0)' '(qB,0)' '(qA,1)' '(qC,0)' '(qB,1)' '(qC,1)' HALT; do
    want+="v $head  $system"$'\n'
    want+="$(printf '%*s' $((${#head} + 4)) '').rc 9.9.9 42 ms"$'\n\n'
done
check "rcbanner week: a frame a day, Monday to Sunday, the startup time" \
    "$(redraw_week week tiny nologs |
        sed -E 's/ \((tty|pts)[^)]*\)$//'; echo .)" "$want."

# twice: a redraw's time must not add up into the next one's
got="$(ISGRC="$tmp/rc" zsh -f -c '
    source $ISGRC/zsh/banner.zsh
    _banner_ms=5000
    log_slow() { sleep 0.2 }
    # rcbanner sources the banner again, which resets the registry
    print "BANNER_LOG_FUNCS=( info_shell log_slow )" >> $ISGRC/zsh/banner.zsh
    rcbanner; rcbanner; print "kept $_banner_ms"
' | sed -nE 's/.*\.rc.* ([0-9]+) ms.*/\1/p; /^kept/p')"
{ read -r one; read -r two; read -r kept; } <<< "$got"
check "rcbanner: the startup time plus the redraw's own" \
    "$((one >= 5200 && one < 9000)) $((two >= 5200 && two < 9000)) $kept" \
    "1 1 kept 5000"

# the date and weekday of each frame, from the line nomascot puts it on
dates="$(redraw_week nomascot week | sed -n 's/^      \(.*\) ..:..$/\1/p' | grep -v rc)"
want="$(zsh -f -c '
    zmodload zsh/datetime
    strftime -s dow %u $EPOCHSECONDS; strftime -s hour %H $EPOCHSECONDS
    for d in {1..7}; do
        strftime "%a %d %b %Y" \
            $(( EPOCHSECONDS + (d - dow) * 86400 + (12 - hour) * 3600 ))
    done
')"
check "rcbanner week: each frame dated its day of this week" "$dates" "$want"

# origin <env assignment>...: info_origin's line, utmp and Tailscale faked
origin() {
    env -u SSH_CONNECTION -u SSH_TTY -u SUDO_USER -u ISG_SSH_FROM "$@" \
        zsh -f -c '
        source "$1/zsh/banner.zsh"
        _banner_sudo_origin() { print -r -- "$FAKE_UTMP" }
        path=()
        info_origin
        print -rl -- "${_banner_info_lines[@]}"
    ' _ "$repo"
}
tcp='SSH_CONNECTION=10.0.0.2 51000 10.0.0.1 22'
check "origin: nothing in a local shell" "$(origin)" ""
check "origin: ssh, from a named peer" \
    "$(origin "$tcp" ISG_SSH_FROM=mac)" "ssh from mac (10.0.0.2)"
check "origin: ssh, from an address" "$(origin "$tcp")" "ssh from 10.0.0.2"
check "origin: ssh over vsock, no address" \
    "$(origin 'SSH_CONNECTION=UNKNOWN 65535 UNKNOWN 65535')" "ssh"
check "origin: sudo on a local box" "$(origin SUDO_USER=isg)" "sudo from isg"
check "origin: sudo over ssh, a forged peer name ignored" \
    "$(origin SUDO_USER=isg FAKE_UTMP=10.0.0.2 ISG_SSH_FROM=forged)" \
    "sudo from isg, ssh from 10.0.0.2"

check "origin: sudo -E over ssh, a forged peer name ignored" \
    "$(origin SUDO_USER=isg "$tcp" ISG_SSH_FROM=forged)" \
    "sudo from isg, ssh from 10.0.0.2"

# two live servers and one that died
socks="$tmp/sockets/tmux-$(id -u)"
mkdir -p "$tmp/bin" "$socks"
zsh -f -c 'zmodload zsh/net/socket; zsocket -l "$1"' _ "$socks/dead"
listeners=()
trap 'kill "${listeners[@]}"; rm -rf "$tmp"' EXIT
for name in a b; do
    zsh -f -c 'zmodload zsh/net/socket; zsocket -l "$1"; fd=$REPLY
        while zsocket -a $fd; do exec {REPLY}>&-; done
    ' _ "$socks/$name" >/dev/null 2>&1 &
    listeners+=( $! )
    until [[ -S $socks/$name ]]; do sleep 0.05; done
done
cat > "$tmp/bin/orchbus" <<'EOF'
#!/bin/sh
echo "called" >> "$(dirname "$0")/calls"
case "$TMUX" in
    */a,*) echo "$ORCHBUS_JSON" ;;
    *) echo "${ORCHBUS_JSON_B:-[]}" ;;
esac
EOF
chmod +x "$tmp/bin/orchbus"

agents_log() {
    ORCHBUS_JSON="$2" BANNER_MODE="$1" PATH="$tmp/bin:$PATH" TMUX= \
        ORCHBUS_JSON_B="${3-}" TMUX_TMPDIR="$tmp/sockets" zsh -f -c '
        source "$1/zsh/banner.zsh"
        log_agents
        print -rl -- "${_banner_log_lines[@]}"
    ' _ "$repo"
}

pane() { printf '{"agent":"%s","window":"%s","glyph":"%s","topic":"a, }"}' \
    "$1" "$2" "$3"; }
json="[$(pane CC rc/main:1 '[!]'),$(pane CC 'my box:4' '[=]'),"
json+="$(pane CC rc/main:2 '[*]'),$(pane OC rc/main:3 '[.]'),"
json+="$(pane CC 'my box:5' '[!]')]"
check "claude: Claude Code panes by state, worst first, on their server" \
    "$(agents_log tiny "$json")" $'cc\t[!] 2  [*] 1  [=] 1 (a:4)'

want=$'cc\t[!] 2  [*] 1  [=] 1 (a:4)'
want+=$'\ncc\t[!] 1  [*] 1 {rc/main:2}'
want+=$'\ncc\t[!] 1  [=] 1 {my box:2}'
check "claude long: then a line per session" \
    "$(agents_log 'tiny long' "$json")" "$want"

check "claude: short is the default, and beats long" \
    "$(agents_log 'tiny long short' "$json")" "$(agents_log tiny "$json")"

check "claude: logs pairs with long" \
    "$(agents_log 'tiny logs long' "$json")" "$want"
check "claude: logs alone, or with short, is short" \
    "$(agents_log 'tiny logs' "$json"; agents_log 'logs short' "$json")" \
    "$(agents_log tiny "$json"; agents_log tiny "$json")"
check "claude: nologs beats logs long" \
    "$(agents_log 'tiny logs long nologs' "$json")" ""

check "claude: a line per server" \
    "$(agents_log tiny "[$(pane CC x:1 '[!]')]" "[$(pane CC y:1 '[=]')]")" \
    $'cc\t[!] 1 (a:1)\ncc\t[=] 1 (b:1)'

json="[$(pane CX m:1 '[=]'),$(pane OC m:2 '[.]'),$(pane FX m:3 '[*]'),"
json+="$(pane CC m:4 '[=]'),$(pane CX n:1 '[!]')]"
want=$'cc\t[=] 1 (a:1)\ncx\t[!] 1  [=] 1 (a:2)\ncx\t[=] 1 (b:1)'
want+=$'\nfx\t[*] 1 (a:1)'
check "agents: cc, cx, then fx, each on every server" \
    "$(agents_log tiny "$json" "[$(pane CX x:1 '[=]')]")" "$want"
want=$'cc\t[=] 1 (a:1)\ncc\t[=] 1 {m:1}\ncx\t[!] 1  [=] 1 (a:2)'
want+=$'\ncx\t[=] 1 {m:1}\ncx\t[!] 1 {n:1}'
want+=$'\nfx\t[*] 1 (a:1)\nfx\t[*] 1 {m:1}'
check "agents long: each agent's sessions under it" \
    "$(agents_log 'tiny long' "$json")" "$want"

check "claude: no panes, no line" "$(agents_log tiny '[]')" ""

rm -f "$tmp/bin/calls"
agents_log 'tiny nologs' "$json" >/dev/null
agents_log off "$json" >/dev/null
check "claude: orchbus not run when no log is shown" \
    "$([[ -e $tmp/bin/calls ]] && echo called)" ""

cat > "$tmp/bin/tmux" <<'EOF'
#!/bin/sh
echo "$2" >> "$(dirname "$0")/tmux-calls"
case "$3 $5" in
    list-clients*window_name*) printf '/dev/ttys9\trc\t2:vim\n'; exit ;;
    list-clients*) echo "/dev/ttys9 rc"; exit ;;
esac
case " $DETACHED " in
    *" ${2##*/} "*) echo "0 rc" ;;
    *) echo "1 rc" ;;
esac
EOF
cat > "$tmp/bin/who" <<'EOF'
#!/bin/sh
echo "$WHO"
EOF
chmod +x "$tmp/bin/tmux" "$tmp/bin/who"

tmux_log() {
    BANNER_MODE="$1" PATH="$tmp/bin:$PATH" TMUX="${2-}" DETACHED="${3-}" \
        TMUX_TMPDIR="$tmp/sockets" zsh -f -c '
        source "$1/zsh/banner.zsh"
        log_tmux
        print -rl -- "${_banner_log_lines[@]}"
    ' _ "$repo"
}
check "tmux: each live server with its attached session" \
    "$(tmux_log tiny)" $'tm\ta:1 b:1 (a:rc*, b:rc*)'
check "tmux: a star after the server this shell is in" \
    "$(tmux_log tiny "$socks/b,1,0")" $'tm\ta:1 b:1* (a:rc*, b:rc*)'
check "tmux: brackets at the end, on the first server or the last" \
    "$(tmux_log tiny "$socks/a,1,0" b; tmux_log tiny "$socks/b,1,0" a)" \
    $'tm\ta:1* b:1 (a:rc*)\ntm\ta:1 b:1* (b:rc*)'
check "tmux: nothing attached, no brackets" \
    "$(tmux_log tiny "$socks/b,1,0" 'a b')" $'tm\ta:1 b:1*'
check "tmux long: the same star" \
    "$(tmux_log 'tiny long' "$socks/b,1,0" | sed -n 1p)" $'tm\ta:1 b:1*'
check "tmux long: a line per connection, its server named" \
    "$(tmux_log 'tiny long')" \
    $'tm\ta:1 b:1\ntm\tttys9 a:rc 2:vim\ntm\tttys9 b:rc 2:vim'
check "tmux: over ssh, marked # and listed by host, servers named" \
    "$(WHO='isg ttys9 Dec 26 19:00 (box)' tmux_log tiny)" \
    $'tm\ta:1 b:1 (a:rc#, b:rc#)\ntm\ta:rc, b:rc from box'
check "tmux: short is the default, and beats long" \
    "$(tmux_log 'tiny long short')" "$(tmux_log tiny)"
check "tmux: not run for a dead socket" \
    "$(grep -c /dead "$tmp/bin/tmux-calls")" 0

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
    "$(pr_log full)" $'pr\t[!] 2  [c] 1  [✓] 2 (0m)'

want=$'pr\t[c] 1  [✓] 2  a (0m)\npr\t[!] 2         long-name'
check "pr long: a line per repo, as pr sorts them, the age on the first" \
    "$(pr_log 'full long')" "$want"
check "pr: short is the default, and beats long" \
    "$(pr_log 'full long short')" "$(pr_log full)"

printf '%s\n' '[✓]' '[!]' > "$tmp/cache/zsh/pr"
check "pr: a cache from before repos were saved shows nothing" \
    "$(pr_log full)" ""

check "pr: no line when no log is shown" "$(pr_log 'tiny nologs')" ""

aligned="$(BANNER_MODE='tiny nomascot' zsh -f -c '
    setopt prompt_subst
    source "$1/zsh/banner.zsh"
    BANNER_LOG_FUNCS=( fake_logs )
    fake_logs() {
        banner_log tm "a:1 (rc*) b:12* (x y*)"
        banner_log tm "a line longer than any bracketed"
        banner_log ssh "k (loaded)"
        banner_log cc "[=] 1 {my (box):2}"
        banner_log "Identity added: x"
        banner_log "100% \$(echo ran)"
    }
    banner_render
' _ "$repo" | sed -e $'s/\e\\[[0-9;]*m//g' -e 1,2d)"
want=$'    $ tm   a:1 (rc*) b:12* (x y*)'
want+=$'\n    $ tm   a line longer than any bracketed'
want+=$'\n    $ ssh  k               (loaded)'
want+=$'\n    $ cc   [=] 1           {my (box):2}'
want+=$'\n    $ Identity added: x\n    $ 100% $(echo ran)'
check "logs: labels and last brackets aligned, text literal" "$aligned" "$want"

# wrapped <columns> <text>: the line under a cc one that sets the column
wrapped() {
    COLUMNS="$1" BANNER_MODE='tiny nomascot' zsh -f -c '
        source "$1/zsh/banner.zsh"
        BANNER_LOG_FUNCS=( fake_logs )
        fake_logs() { banner_log tm "$logged"; banner_log cc "0123456789 (d:5)" }
        logged=$2
        banner_render
    ' _ "$repo" "$2" | sed -n '/ tm /,/ cc /p' | sed '$d'
}
want=$'    $ tm  a:1        (a:1*, a:2*, a:3*)\n'
want+=$'                     (a:4*, b:1*, b:2*)\n'
want+=$'                     (b:3*)'
check "logs: three items a bracket, the rest below it" \
    "$(wrapped 100 'a:1 (a:1*, a:2*, a:3*, a:4*, b:1*, b:2*, b:3*)')" "$want"
name=0123456789012345678901234
want="    \$ tm  a:1        (a:$name, b:$name)"$'\n'
want+="                     (c:$name)"
check "logs: at most 100 columns" \
    "$(wrapped 200 "a:1 (a:$name, b:$name, c:$name)")" "$want"
want=$'    $ tm  a:1        {a:1*, a:2*, a:3*}\n                     {a:4*}'
check "logs: a brace wraps the same" \
    "$(wrapped 100 'a:1 {a:1*, a:2*, a:3*, a:4*}')" "$want"
want=$'    $ tm  a:1        (a:01234567)\n                     (b:01234567)'
check "logs: or the terminal's, if narrower" \
    "$(wrapped 40 'a:1 (a:01234567, b:01234567)')" "$want"

exit "$fail"
