# startup banner: mascot · status lines · quiet logs
#
#          v q₀        isg@zsh
#   ┄┬─┬─┬─┬─┬─┬┄      .rc (v0.11.0) · 77 ms · local
#   ┄┤0│1│1│0│1├┄      Wed 11 Jun 2026 20:42:07
#   ┄┴─┴─┴─┴─┴─┴┄
#   δ(q₀,0)=⟨B,1,R⟩
#
#     % tm  · *default:9 (rc*)
#     % cc  · [!] 1  [*] 2  [=] 6
#     % pr  · [!] 1  [✓] 4 · 2h
#     % ssh · delos-new · ed25519 SHA256:x2/Eb39 · loaded
#
# Modes
#   BANNER_MODE holds words from three independent choices; unset, it is
#   'tiny nomascot nologs'. A set value replaces that default, so full,
#   which hides nothing, draws all of the banner above. Set it in
#   ~/.zshrc.local; `rcbanner mini` previews one.
#
#   size       full (when none is given), mini or tiny; the smallest wins
#     full     the mascot beside the info lines, as above
#     mini     three lines: the mascot's head and its δ, the identity; the
#              .rc version, startup time and session kind; the date
#     tiny     two lines: the head with the symbol it reads, .rc version,
#              identity and startup time; the date. No blank line above
#   nomascot   the mascot's place goes to %_, in the prompt's directory blue
#   nologs     drops the logs
#   long       the logs in detail: tm a line per client, cc and pr a line
#              per session and per repo; without it, one line each
#   off        nothing at all
#
#   The log funcs run in every mode, off too: their side effects
#   (ssh-agent) still matter.
#
#   BANNER_MODE='nomascot nologs'
#
#     %_  isg@zsh
#         .rc (v0.11.0) · 77 ms · local
#         Wed 11 Jun 2026 20:42:07
#
#   BANNER_MODE='mini nologs'
#
#     v q₀  δ(q₀,0)=⟨B,1,R⟩  isg@zsh
#                            .rc (v0.11.0) · 77 ms · local
#                            Wed 11 Jun 2026 20:42:07
#
#   BANNER_MODE='mini nomascot nologs'
#
#     %_  isg@zsh
#         .rc (v0.11.0) · 77 ms · local
#         Wed 11 Jun 2026 20:42:07
#
#   BANNER_MODE='tiny nologs'
#
#   v (q₀,0)  .rc (v0.11.0) · isg@zsh · 77 ms
#             Wed 11 Jun 2026 20:42:07
#
#   BANNER_MODE='tiny nomascot nologs' (the default)
#
#   %_  .rc (v0.11.0) · isg@zsh · 77 ms
#       Wed 11 Jun 2026 20:42:07
#
#   Without nologs, each keeps its logs below, as the banner above does.
#
# Interface
#   banner_info "text"        add a status line, shown right of the mascot
#                             (prompt escapes allowed: %B %F{..} %~ %D{..} ...)
#   BANNER_LOG_FUNCS=( ... )  registry of log funcs, run in order by render —
#                             each func holds one log message (below)
#   banner_log  "text"        add a dim log line, shown below the banner
#   banner_run  cmd ...       run a noisy command, demoting its output to logs
#   banner_render             consume the registry and draw — call once, last
#   rcbanner [modes]          redraw it now in BANNER_MODE's words (default
#                             full), e.g. to see the date and logs in tiny;
#                             with week, once per day, Monday to Sunday
#   rcs                       redraw it in BANNER_MODE's own words, logs
#                             shown
#
# Config
#   BANNER_MODE=modes          what to draw (default 'tiny nomascot
#                              nologs'): see Modes
#   BANNER_ACCENT=color        mascot color (default: 244, a mid grey that
#                              holds up on both the dark and light background).
#                              Any %F{..} value: a base name, or 0-255. Note
#                              zsh has no `grey`/`gray` name — both fall back
#                              to the default foreground — so greys need a
#                              number.
#   BANNER_INFO_OFFSET=n       rows the info lines start below the mascot's
#                              top (default 1)
# ----------------------------------------------------------------------------

typeset -ga BANNER_LOG_FUNCS=()
typeset -ga _banner_info_lines=()
typeset -ga _banner_log_lines=()

banner_info() { _banner_info_lines+=("$*") }
banner_log()  { _banner_log_lines+=("$*") }

# A subshell, so the re-source and the log funcs' exports stay out of this
# shell. The time is this shell's own startup, kept from before the re-source.
# unset, not emptied: .zshrc types _BANNER_T0 a float, which reads "" as 0.
#
# week leaves out the logs, which are not the day's, and dates each frame
# from that day's noon, so a DST change in the week can't shift it a day.
rcbanner() {
    (
        unset _BANNER_T0
        _banner_startup_ms=$_banner_ms
        source ${ISGRC:-$HOME/.rc}/zsh/banner.zsh
        local mode=${(j: :)argv:#week}
        if (( ! $argv[(Ie)week] )); then
            BANNER_MODE=${mode:-full} banner_render
        elif zmodload zsh/datetime 2>/dev/null; then
            local -a info=( "${_banner_info_lines[@]}" )
            local d dow hour now day
            strftime -s dow '%u' $EPOCHSECONDS
            strftime -s hour '%H' $EPOCHSECONDS
            strftime -s now '%H:%M:%S' $EPOCHSECONDS
            info_date() {
                _banner_date="$day $now"
                banner_info "$_banner_date"
            }
            BANNER_LOG_FUNCS=( info_shell info_date )
            for d in {1..7}; do
                __isg::beaver_mascot $d
                strftime -s day '%a %d %b %Y' \
                    $(( EPOCHSECONDS + (d - dow) * 86400 + (12 - hour) * 3600 ))
                _banner_info_lines=( "${info[@]}" )
                BANNER_MODE=${mode:-full} banner_render
            done
        fi
    )
}

# The banner as BANNER_MODE draws it, logs shown: the startup one, unhidden.
# function form: shells from before this still hold `alias rcs`, which
# would turn `rcs()` into a parse error and stop the re-source here.
function rcs {
    local -a mode=( ${=BANNER_MODE:-tiny nomascot nologs} )
    rcbanner ${mode:#nologs}
}

banner_run() {
    local _out _line
    _out="$("$@" 2>&1)"
    for _line in ${(f)_out}; do
        banner_log "$_line"
    done
}

# ── mascot: turing machine tape ──
# Lines may be shorter than _banner_mascot_width (they get padded) but
# never longer (they get truncated). Swap art freely.
#
# A Turing machine is the 7-tuple M = ⟨Q,Γ,b,Σ,δ,q₀,F⟩ (Hopcroft &
# Ullman) — here instantiated as the 3-state busy beaver:
#
#   Q    set of states                   {A, B, C, HALT}
#   Γ    tape alphabet                   {0, 1}
#   b    blank symbol,  b ∈ Γ            0
#   Σ    input symbols, Σ ⊆ Γ∖{b}        {1}
#   δ    transition function             (Q∖F) × Γ ⇀ Q × Γ × {L,R}
#   q₀   initial state, q₀ ∈ Q           A
#   F    final states,  F ⊆ Q            {HALT}
#
# δ takes a pair (current state, symbol under the head) and returns a
# triple (next state, symbol to write, head move):
#
#   δ(q₀, 0) = ⟨B, 1, R⟩
#      │   │     │  │  │
#      │   │     │  │  └─ then move the head one cell Right
#      │   │     │  └──── write 1 over the 0
#      │   │     └─────── switch to state B
#      │   └───────────── ...while reading symbol 0
#      └───────────────── in state q₀ (= state A, the initial state)...
#
# The mascot is that machine at step zero:
#
#          v q₀          head in the initial state q₀ (=A), reading 0
#   ┄┬─┬─┬─┬─┬─┬┄
#   ┄┤0│1│1│0│1├┄        the tape; ┄ = blanks (b=0) to infinity
#   ┄┴─┴─┴─┴─┴─┴┄
#   δ(q₀,0)=⟨B,1,R⟩      the next move, computed but not yet taken
#
# The machine looks up δ for (q₀, 0) — the top-left entry of the busy
# beaver state table. One step later the tape would read 0│1│1│1│1 and
# the head would sit one cell to the right, labeled v q_B. So the
# banner is a freeze-frame of the machine mid-thought.
#
# Why it ever stops: δ is partial — when no rule exists for the current
# (state, symbol) pair, the machine halts. The busy beaver reaches the
# explicit HALT ∈ F state after 13 steps, having written six 1s — the
# most a 3-state machine can do and still terminate. A fitting mascot
# for a shell: maximum output, guaranteed to terminate.
typeset -ga _banner_mascot=(
    '       v q₀'
    '┄┬─┬─┬─┬─┬─┬┄'
    '┄┤0│1│1│0│1├┄'
    '┄┴─┴─┴─┴─┴─┴┄'
    'δ(q₀,0)=⟨B,1,R⟩'
)
typeset -g _banner_mascot_width=16 _banner_head=

# Alternative: signed with the formal 7-tuple instead of a transition
#   '       v q₀'
#   '┄┬─┬─┬─┬─┬─┬┄'
#   '┄┤0│1│1│0│1├┄'
#   '┄┴─┴─┴─┴─┴─┴┄'
#   '⟨Q,Γ,b,Σ,δ,q₀,F⟩'
#
# Alternative: tape spells the owner, head parked on `i`
#   '       v'
#   '┄┬─┬─┬─┬─┬─┬┄'
#   '┄┤0│1│i│s│g├┄'
#   '┄┴─┴─┴─┴─┴─┴┄'
#
# Alternative: chunky block tape (delos style)
#   '      ▗█▖'
#   '▄▄▄▄▄▄▟█▙▄▄▄▄'
#   '▌0▐1▐0█1█▌1▐0'
#   '▀▀▀▀▀▀▀▀▀▀▀▀▀'

# ── toy: the beaver walks its δ table through the week ──
# The run reads seven (state, symbol) pairs: the six rows of δ, then
# HALT. Each weekday freezes the machine at the first step that reads
# the next of them, so the head and its pending transition differ every
# day. This overwrites the static array above with that frame: the tape
# window head ± 2, the state, and the triple (HALT → H).
#
#   Mon   0  ┄┤0│0│0│0│0├┄  δ(qA,0)=⟨B,1,R⟩  reborn on a blank tape
#   Tue   1  ┄┤0│1│0│0│0├┄  δ(qB,0)=⟨A,1,L⟩  first 1 planted
#   Wed   2  ┄┤0│0│1│1│0├┄  δ(qA,1)=⟨C,1,L⟩  bounced back onto a 1
#   Thu   3  ┄┤0│0│0│1│1├┄  δ(qC,0)=⟨B,1,L⟩  C's only visit to a blank
#   Fri   6  ┄┤0│1│1│1│1├┄  δ(qB,1)=⟨B,1,R⟩  left edge sealed; B's
#                                            self-loop sweeps right
#   Sat  12  ┄┤1│1│1│1│1├┄  δ(qC,1)=⟨H,1,R⟩  six 1s down, one move left
#   Sun  13  ┄┤1│1│1│1│0├┄  δ(HALT,·) = ∅ ∎  HALT ∈ F; the machine rests
#
# The state alone repeats across the week, so tiny shows _banner_head:
# the head with the symbol it reads. Monday it is reborn at step zero.
__isg::beaver_mascot() {
    local -a week=( 0 1 2 3 6 12 13 )
    local -i steps=$week[$1] head=0 i
    local state=A sym label move
    local -a rule cells
    local -A tape
    local -A delta=(
        A0 '1 R B'   A1 '1 L C'
        B0 '1 L A'   B1 '1 R B'
        C0 '1 L B'   C1 '1 R HALT'
    )
    for (( i = 0; i < steps; i++ )); do
        sym=${tape[$head]:-0}
        rule=( ${=delta[${state}${sym}]} )
        (( ${#rule} )) || break
        tape[$head]=$rule[1]
        if [[ $rule[2] == R ]]; then (( head++ )); else (( head-- )); fi
        state=$rule[3]
    done
    for i in {-2..2}; do
        cells+=( "${tape[$(( head + i ))]:-0}" )
    done
    sym=${tape[$head]:-0}
    rule=( ${=delta[${state}${sym}]} )
    label="q$state"; [[ $state == HALT ]] && label='HALT'
    if (( ${#rule} )); then
        move="δ($label,$sym)=⟨${rule[3]/HALT/H},$rule[1],$rule[2]⟩"
    else
        move="δ($label,·) = ∅ ∎"
    fi
    _banner_head="v ($label,$sym)"
    [[ $state == HALT ]] && _banner_head='v HALT'
    _banner_mascot=(
        "      v $label"
        '┄┬─┬─┬─┬─┬─┬┄'
        "┄┤$cells[1]│$cells[2]│$cells[3]│$cells[4]│$cells[5]├┄"
        '┄┴─┴─┴─┴─┴─┴┄'
        "$move"
    )
}

if zmodload zsh/datetime 2>/dev/null; then
    strftime -s _isg_dow '%u' $EPOCHSECONDS   # 1 = Monday .. 7 = Sunday
    __isg::beaver_mascot $_isg_dow
    unset _isg_dow
fi

banner_render() {
    local -i i rows width nomascot off=${BANNER_INFO_OFFSET:-1}
    local fn mascot info line head label accent
    # the prompt's directory colour (isg.zsh-theme), so it follows tt
    local prompt='%B%F{blue}%%_%f%b'
    local -a shell
    local -a mode=( ${=BANNER_MODE:-tiny nomascot nologs} )
    {
        # consume the log registry — funcs run in the current shell, so
        # exports they make (e.g. SSH_AUTH_SOCK) persist in the session
        for fn in "${BANNER_LOG_FUNCS[@]}"; do
            (( $+functions[$fn] )) && $fn
        done
        (( ${mode[(Ie)off]} )) && return 0
        (( nomascot = ${mode[(Ie)nomascot]} ))
        accent="%F{${BANNER_ACCENT:-244}}"
        (( ${mode[(Ie)tiny]} )) || print
        if (( ${mode[(Ie)tiny]} )); then
            head=${_banner_head:-${(j: :)${=_banner_mascot[1]}}}
            mascot="${accent}${head}%f"
            (( nomascot )) && head='%_' mascot=$prompt
            info="${accent}(v$_banner_rc)%f"
            shell=( ${_banner_rc:+".rc $info"}
                    ${_banner_info_lines[1]:+"$_banner_info_lines[1]"}
                    ${_banner_ms:+"$_banner_ms ms"} )
            print -P -- "${mascot}  ${(j: · :)shell}"
            [[ -n $_banner_date ]] \
                && print -P -- "${(l:${#head}+2:)}$_banner_date"
        elif (( ${mode[(Ie)mini]} )); then
            # the identity, info_shell's line, then the date
            head="${(j: :)${=_banner_mascot[1]}}  ${_banner_mascot[-1]}"
            mascot="${accent}${head}%f"
            (( nomascot )) && head='%_' mascot=$prompt
            print -P -- "  ${mascot}  ${_banner_info_lines[1]}"
            info="${accent}(v$_banner_rc)%f"
            shell=( ${_banner_rc:+".rc $info"}
                    ${_banner_ms:+"$_banner_ms ms"}
                    ${_banner_session:+"$_banner_session"} )
            print -P -- "  ${(l:${#head}+2:)}${(j: · :)shell}"
            [[ -n $_banner_date ]] \
                && print -P -- "  ${(l:${#head}+2:)}$_banner_date"
        elif (( nomascot )); then
            for (( i = 1; i <= ${#_banner_info_lines}; i++ )); do
                head='  '
                (( i == 1 )) && head=$prompt
                print -P -- "  ${head}  ${_banner_info_lines[i]}"
            done
        else
            rows=$(( ${#_banner_mascot} > ${#_banner_info_lines} + off \
                     ? ${#_banner_mascot} : ${#_banner_info_lines} + off ))
            for (( i = 1; i <= rows; i++ )); do
                mascot="${_banner_mascot[i]:-}"
                info=""
                (( i > off )) && info="${_banner_info_lines[i - off]:-}"
                mascot=${(r:${_banner_mascot_width}:)mascot}
                print -P -- \
                    "  %F{${BANNER_ACCENT:-244}}${mascot}%f   ${info}"
            done
        fi
        if (( ! ${mode[(Ie)nologs]} && ${#_banner_log_lines} )); then
            print
            # no colour of their own: the logs take the default foreground,
            # the same as the info lines beside the mascot, in both themes.
            # A one-word label before the first " · " is padded to the
            # widest, so the dots line up; other lines print as they are.
            for line in "${_banner_log_lines[@]}"; do
                label=${line%% · *}
                [[ $label != $line && $label != *' '* ]] \
                    && (( ${#label} > width )) && width=${#label}
            done
            for line in "${_banner_log_lines[@]}"; do
                label=${line%% · *}
                [[ $label != $line && $label != *' '* ]] \
                    && line="${(r:width:)label} · ${line#* · }"
                print -P -- "    %% ${line//\%/%%}"
            done
        fi
        print
    } always {
        # consumed — a re-source/re-render starts clean
        _banner_info_lines=() _banner_log_lines=()
    }
}

# ── log registry ──
# Most register a dim log line below the banner: banner_render walks
# BANNER_LOG_FUNCS top-to-bottom and each listed func calls banner_log "text"
# (and may do the startup work that produces it — banner_run demotes a noisy
# command's whole output into the logs when a line of its own won't do).
# Add a func below and list it in the registry; remove a line to silence it.
#
# banner_session_info and banner_net_info are the exceptions: they print instead
# of registering, because they feed the info lines beside the mascot rather
# than the logs. info_shell feeds them too, but registers: the timing must be
# read at render time, after ~/.zshrc.local. info_date follows it, so the date
# sits below the shell line.

BANNER_LOG_FUNCS=(
    info_shell
    info_date
    log_tmux
    log_claude
    log_pr
    log_ssh
)

# .rc version + startup time + session kind, e.g. ".rc (v0.11.0) · 61 ms ·
# local"; the version in the mascot's grey.
# _BANNER_T0 is stamped on .zshrc line 1; unset, the timing is the one rcbanner
# kept, or dropped; the version too if VERSION is unreadable. $(<file) reads it
# without a fork.
info_shell() {
    local -a seg
    _banner_rc= _banner_ms=$_banner_startup_ms
    [[ -n $ISGRC && -r $ISGRC/VERSION ]] && _banner_rc=$(<$ISGRC/VERSION)
    if [[ -n $_BANNER_T0 ]]; then
        local -i ms=$(( (EPOCHREALTIME - _BANNER_T0) * 1000 ))
        _banner_ms=$ms
    fi
    local v="%F{${BANNER_ACCENT:-244}}(v$_banner_rc)%f"
    seg=( ${_banner_rc:+".rc $v"} ${_banner_ms:+"$_banner_ms ms"}
          ${_banner_session:+"$_banner_session"} )
    banner_info "${(j: · :)seg}"
}

info_date() {
    _banner_date="%D{%a %d %b %Y %H:%M:%S}"
    banner_info "$_banner_date"
}

# The ssh origin recovered from utmp, computed at most once.
#
# sudo is the hard case for both info lines below. `Defaults env_reset` wipes
# SSH_CONNECTION *and* SSH_TTY, so a root shell on a remote box inherits
# nothing and naive code falls through to "local" — the one claim that is
# certainly false there. The environment cannot be trusted back into place
# either: those variables are plain strings, so `SSH_CONNECTION="..." sudo -s`
# would forge the line. utmp is the answer instead — sshd wrote the entry at
# login, sudo cannot touch it, and `who -m` reads the one for the tty on stdin.
# The parenthesised field is the origin; a local login has none, and a tmux
# pane has no utmp entry at all on darwin, so both yield "" and the callers
# fall back to saying nothing rather than guessing.
#
# The probe costs a fork, so callers gate it on SUDO_USER, which sudo sets
# itself: an ordinary interactive startup never reaches here and stays
# subprocess-free.
_banner_sudo_origin() {
    local line=$(command who -m 2>/dev/null)
    [[ $line == *'('*')' ]] || return 0
    print -r -- ${${line##*\(}%\)}
}

# The peer's name, into REPLY: the one its zsh sent (LC_ISG_FROM, kept as
# ISG_SSH_FROM by .zshenv) unless $2 is 0, else Tailscale's for a tailnet
# address. No DNS: a slow resolver would stall the login. 1 when unnamed.
_banner_peer_name() {
    local -a names
    REPLY=
    if [[ $2 != 0 && -n $ISG_SSH_FROM ]]; then
        REPLY=$ISG_SSH_FROM
        return 0
    fi
    [[ $1 == (100.<64-127>.<->.<->|fd7a:115c:a1e0:*) ]] || return 1
    (( $+commands[tailscale] )) || return 1
    # The first Name: is the machine's (the second is the user's).
    names=( ${(M)${(f)"$(command tailscale whois $1 2>/dev/null)"}:#*Name:*} )
    REPLY=${${${names[1]#*Name:}// /}%%.*}
    [[ -n $REPLY ]]
}

# session kind, e.g. "local" / "ssh from isg-darwin-sigma" — what kind of
# session, so it ends the shell line rather than being buried in the logs.
# Printed, not registered: it is read once at source time into
# _banner_session, for info_shell and mini's second line.
#
# The peer follows "ssh from" only when _banner_peer_name knows its name.
# Deliberately address-free — the numbers live on their own line, so this
# one answers "what kind" and never makes you read an IP to find out you are
# simply at home.
#
# SUDO_USER names who made the jump and rides along on every branch. Under sudo
# on a local box the origin probe finds no parenthesis, so the line says only
# "via isg" — no session kind, because utmp cannot prove one.
# Under sudo only Tailscale names the peer: sudo -E would carry a forged
# ISG_SSH_FROM through.
banner_session_info() {
    local where origin REPLY
    if [[ -n $SSH_CONNECTION || -n $SSH_TTY ]]; then
        where="ssh"
        _banner_peer_name "${${=SSH_CONNECTION}[1]}" && where+=" from $REPLY"
    elif [[ -n $SUDO_USER ]]; then
        origin=$(_banner_sudo_origin)
        if [[ -n $origin ]]; then
            where="ssh"
            _banner_peer_name $origin 0 && where+=" from $REPLY"
        fi
    else
        where="local"
    fi
    print -r -- \
        "${where}${where:+${SUDO_USER:+ · }}${SUDO_USER:+via $SUDO_USER}"
}

# the two addresses, e.g. "100.81.165.60 · ssh from 100.70.55.75" — this end of
# the connection first, then the peer, so the line reads inward-out: at which
# address, reached from where. Second info line, directly under the identity.
#
# Both come out of $SSH_CONNECTION, "<client-ip> <client-port> <server-ip>
# <server-port>": field 3 is this end of the socket, i.e. the address the
# client actually reached, which is the useful one on a multi-homed box. No
# ifconfig/ip subprocess at startup — sshd already knows.
#
# Prints nothing on a local login, and .zshrc then skips the line entirely:
# there is no peer to name, and this machine's own address would cost a fork to
# learn — too much for a number you did not ask for. Under sudo only the origin
# survives (utmp records where the login came from, not which local address it
# landed on), so the line degrades to "ssh from <origin>" rather than lying
# about this end.
banner_net_info() {
    local here there
    if [[ -n $SSH_CONNECTION ]]; then
        local -a conn=( ${=SSH_CONNECTION} )
        here=$conn[3] there=$conn[1]
        # sshd's word for a socket without addresses, e.g. Lima's vsock.
        [[ $here == UNKNOWN ]] && here=
        [[ $there == UNKNOWN ]] && there=
    elif [[ -n $SUDO_USER ]]; then
        there=$(_banner_sudo_origin)
    fi
    [[ -z $here && -z $there ]] && return 0
    print -r -- "${here}${here:+${there:+ · }}${there:+ssh from $there}"
}

# tmux, one laconic line — the whole server picture as slug:sessions, with the
# attached sessions named in brackets, e.g.
# "tm · a:1 *default:9 (rc*) misc:4". A server with nothing attached carries
# no bracket at all, so the eye lands on the session actually holding a client.
# Every socket in $TMUX_TMPDIR/tmux-$UID is one server; a stale one answers
# nothing and is skipped, so only live servers are listed, socket order.
# list-sessions prints a client count per session — 0 means detached, and a
# session held by two windows scores two stars: "default:9 (rc**)".
# A client attached over ssh spends a "#" instead, so "misc*#" is one local
# window plus one remote one and "work#" is a session nobody here is watching.
# The server this very shell sits in gets a leading star, "*default:10 (rc*)",
# so the picture says which of several servers you are actually inside.
# $TMUX is "<socket>,<pid>,<session>"; both sides go through :A because
# /tmp is a symlink on darwin and the glob and $TMUX spell it differently.
# Silent when tmux is absent or no server is alive.
# Skipped when no log is shown: every socket, dead ones too, costs a fork.
#
# Remoteness is not a tmux fact: none of the #{client_*} formats expose the
# peer, so it comes from utmp the same way banner_host_info gets it — match
# #{client_tty} against `who`, whose parenthesised field is the origin. That
# costs one fork for `who` plus one list-clients per live server, so the whole
# lookup is skipped when `who` shows nobody logged in from elsewhere, which is
# every ordinary local login: one fork, and both the "#" and the per-host lines
# below stay quiet.
log_tmux() {
    local -a mode=( ${=BANNER_MODE:-tiny nomascot nologs} )
    (( ${mode[(Ie)nologs]} || ${mode[(Ie)off]} )) && return 0
    (( $+commands[tmux] )) || return 0
    local -i long=${mode[(Ie)long]}
    local sock line mark here self tty sess host
    local fmt=$'#{client_tty}\t#{client_session}\t'
    fmt+='#{window_index}:#{window_name}'
    local -a sessions attached servers clients
    # rsess is host -> sessions and spans every server, so a box attached to
    # sessions on two of them is named once; rcount is per server, since
    # session names only mean anything inside one.
    local -A origin rcount rsess
    [[ -n $TMUX ]] && here=${${TMUX%%,*}:A}
    # tty -> origin, remote logins only. Empty means nobody is on from
    # elsewhere, and every list-clients call below is then pointless.
    for line in ${(f)"$(command who 2>/dev/null)"}; do
        [[ $line == *'('*')' ]] || continue
        origin[${${=line}[2]}]=${${line##*\(}%\)}
    done
    for sock in ${TMUX_TMPDIR:-/tmp}/tmux-${UID}/*(=N); do
        # "<attached> <name>" per session — the count leads so a name
        # containing spaces still survives the ${line#* } split below.
        sessions=( ${(f)"$(command tmux -S $sock list-sessions \
            -F '#{session_attached} #{session_name}' 2>/dev/null)"} )
        (( ${#sessions} )) || continue
        rcount=()
        if (( ${#origin} )); then
            # tty leads here for the same reason the count leads above: a tty
            # never contains a space, a session name may.
            for line in ${(f)"$(command tmux -S $sock list-clients \
                -F '#{client_tty} #{client_session}' 2>/dev/null)"}; do
                tty=${line%% *} sess=${line#* }
                host=${origin[${tty:t}]}
                [[ -n $host ]] || continue
                (( rcount[$sess]++ ))
                # two windows from one box are two marks but one mention
                [[ ,${rsess[$host]}, == *,$sess,* ]] \
                    || rsess[$host]+="${rsess[$host]:+,}$sess"
            done
        fi
        attached=()
        for line in $sessions; do
            # #{session_attached} is a client COUNT, not a flag, so spend one
            # mark per client: two windows on the same session read "rc**".
            local -i n=${line%% *} r
            sess=${line#* }
            (( n )) || continue
            r=${rcount[$sess]:-0}
            # clamp: list-sessions and list-clients are two calls, so a client
            # that attached between them would otherwise overrun the count
            (( r > n )) && r=n
            attached+=( "${sess}${(l:n-r::*:)}${(l:r::#:)}" )
        done
        mark=""
        (( ${#attached} )) && mark=" (${(j:,:)attached})"
        self=""
        [[ -n $here && ${sock:A} == $here ]] && self="*"
        if (( long )); then
            servers+=( "${self}${sock:t}:${#sessions}" )
            # tty, server, "session window" — tabs, as names may hold spaces
            for line in ${(f)"$(command tmux -S $sock list-clients \
                -F $fmt 2>/dev/null)"}; do
                tty=${${line%%$'\t'*}:t} line=${line#*$'\t'}
                host=${origin[$tty]}
                clients+=( "$tty"$'\t'"${sock:t}"$'\t'"${line/$'\t'/ }"
                           "${host:+ ← $host}" )
            done
        else
            servers+=( "${self}${sock:t}:${#sessions}${mark}" )
        fi
    done
    (( ${#servers} )) || return 0
    banner_log "tm · ${(j: :)servers}"
    if (( long )); then
        # pairs: "tty<TAB>server<TAB>session window", then " ← host" or ""
        for line host in "${clients[@]}"; do
            tty=${line%%$'\t'*} line=${line#*$'\t'}
            sess=${line#*$'\t'}
            # with one server, its name on every client says nothing
            (( ${#servers} > 1 )) && sess="${line%%$'\t'*}:$sess"
            banner_log "tm · $tty · $sess$host"
        done
        return 0
    fi
    # One line per host, naming what the "#" above can only point at, and
    # nothing at all when every client is local. Host-first because a box you
    # sshed in from usually holds several sessions, so this collapses the
    # repetition the other pivot duplicates; one line each because the list
    # then grows downward instead of running off the right edge — five clients
    # on one line came to 92 columns. (ko) for a stable order: zsh does not
    # promise one for an associative array's keys.
    for host in ${(ko)rsess}; do
        banner_log "tm · remote · ${rsess[$host]//,/, } ← $host"
    done
    return 0    # the loop above may run zero times; don't leak its status
}

# REPLY: "mark n  mark n", the marks given in that order, zero counts left
# out, counting the caller's rows ("key<TAB>mark") whose key is $1, or every
# row when $1 is empty.
_banner_tally() {
    local key=$1 mark
    local -a seg
    local -i n
    shift
    for mark; do
        if [[ -n $key ]]; then
            n=${#${(M)rows:#"$key"$'\t'"$mark"}}
        else
            n=${#${(M)rows:#*$'\t'"$mark"}}
        fi
        (( n )) && seg+=( "$mark $n" )
    done
    REPLY=${(j:  :)seg}
}

# Claude Code panes by state in orchbus's marks, worst first, then the tmux
# server orchbus scans, e.g. "cc · [!] 2  [*] 1  [=] 9 · default"; long adds
# a line per session holding panes, the marks padded so the names line up.
# orchbus costs ~70 ms, a whole startup budget, so it is skipped when no log
# is shown.
log_claude() {
    local -a mode=( ${=BANNER_MODE:-tiny nomascot nologs} )
    (( ${mode[(Ie)nologs]} || ${mode[(Ie)off]} )) && return 0
    (( $+commands[orchbus] && $+commands[jq] )) || return 0
    local -a marks=( '[!]' '[?]' '[*]' '[=]' '[o]' '[.]' ) rows lines
    local sess seg REPLY
    local -i w
    rows=( ${(f)"$(command orchbus scan --json 2>/dev/null | command jq -r \
        '.[] | select(.agent == "CC")
             | "\(.window | sub(":[0-9]+$"; ""))\t\(.glyph)"')"} )
    (( ${#rows} )) || return 0
    _banner_tally '' $marks
    lines=( "$REPLY" "${${${TMUX%%,*}:t}:-default}" )
    if (( ${mode[(Ie)long]} )); then
        for sess in ${(u)rows%%$'\t'*}; do
            _banner_tally "$sess" $marks
            lines+=( "$REPLY" "$sess" )
        done
    fi
    for seg sess in "${lines[@]}"; do
        (( ${#seg} > w )) && w=${#seg}
    done
    for seg sess in "${lines[@]}"; do
        banner_log "cc · ${(r:w:)seg} · $sess"
    done
    return 0
}

# Open PRs by state in the pr picker's marks, worst first, and the list's
# age, e.g. "pr · [!] 2  [c] 1  [✓] 5 · 2h"; long gives a line per repo
# instead, marks then repo, most recently updated first, the age on the
# first. Never fetched here: an unfiltered pr saves the list, so it is as
# fresh as your last look.
log_pr() {
    local -a mode=( ${=BANNER_MODE:-tiny nomascot nologs} )
    (( ${mode[(Ie)nologs]} || ${mode[(Ie)off]} )) && return 0
    local cache=${XDG_CACHE_HOME:-$HOME/.cache}/zsh/pr repo seg age REPLY
    local -a marks=( '[!]' '[x]' '[c]' '[d]' '[~]' '[?]' '[✓]' )
    local -a rows lines mtime
    local -i s w
    [[ -s $cache ]] || return 0
    zmodload -F zsh/stat b:zstat && zmodload zsh/datetime || return 0
    # "owner/repo<TAB>mark" per PR, as pr sorts them
    rows=( ${(f)"$(<$cache)"} )
    _banner_tally '' $marks
    [[ -n $REPLY ]] || return 0
    zstat -A mtime +mtime -- $cache || return 0
    s=$(( EPOCHSECONDS - mtime[1] ))
    if (( s < 3600 )); then age="$(( s / 60 ))m"
    elif (( s < 86400 )); then age="$(( s / 3600 ))h"
    else age="$(( s / 86400 ))d"
    fi
    if (( ! ${mode[(Ie)long]} )); then
        banner_log "pr · $REPLY · $age"
        return 0
    fi
    for repo in ${(u)rows%%$'\t'*}; do
        _banner_tally "$repo" $marks
        lines+=( "$REPLY" "${repo:t}" )
        (( ${#REPLY} > w )) && w=${#REPLY}
    done
    for seg repo in "${lines[@]}"; do
        banner_log "pr · ${(r:w:)seg} · $repo${age:+ · $age}"
        age=
    done
}

# Keys log_ssh keeps in the agent, as paths to the private halves. Empty here
# on purpose: which key a machine holds is a property of that machine, not of
# this config, so ~/.zshrc.local sets it —
#
#     SSH_KEYS=( ~/.ssh/delos-new )
#
# Not a setup/<machine> branch: ~/.zshrc is a symlink into the working tree, so
# a branch-held list empties itself the moment HEAD moves elsewhere.
#
# With the list empty log_ssh reports the agent and stops there — no key is
# touched and no agent is started — so it is safe to register everywhere.
typeset -ga SSH_KEYS=()

# ssh-agent: reuse a reachable agent, add only the keys it is missing —
# was a noisy "Agent pid" / "Identity added" popping on every shell.
#
# One `ssh-add -l` answers both questions asked of the agent: exit 2 means none
# is reachable, and the output is the fingerprint list every key below is
# checked against. So the common case — agent up, everything already loaded —
# costs one fork plus one ssh-keygen per configured key.
#
# The agent line prints unconditionally, keys or none: whether an agent is even
# there is worth knowing on a box you just sshed into, and it is the line that
# explains a later "Permission denied (publickey)".
#
# ssh-add is run with askpass forced and pointed at a binary that fails, which
# is what keeps this safe to register everywhere: on an encrypted key an
# unguarded ssh-add sits on "Enter passphrase for …" and wedges the shell
# before the prompt ever appears — verified under a pty, it waits forever.
# Forced askpass makes it fail instead, and one `ssh-keygen -y -P ""` then
# separates "encrypted" from a real error so the line can say which. Loading an
# encrypted key stays a deliberate act you do by hand.
log_ssh() {
    local key name have out line agent note="" fp type tag
    local -i st n
    have=$(command ssh-add -l 2>/dev/null); st=$?
    if (( st == 2 )); then              # no agent reachable
        # Starting one is only worth a daemon when there is a key to put in it.
        # This function runs at every login on every box, and nothing ever
        # reaps an agent, so an unconditional start strands one per shell that
        # did not inherit a socket. With no keys configured there is nothing to
        # hold, so say what is true and start nothing.
        (( ${#SSH_KEYS} )) || { banner_log "ssh · no agent"; return 0 }
        eval "$(command ssh-agent -s)" >/dev/null 2>&1
        have=$(command ssh-add -l 2>/dev/null); st=$?
        (( st == 2 )) && { banner_log "ssh · unreachable"; return 0 }
        # a flag, not $SSH_AGENT_PID: that variable is often already exported
        # by an agent started long ago, and a reused agent must not claim it
        # has just been started
        note=" · started · pid $SSH_AGENT_PID"
    fi
    if (( st == 0 )); then
        local -a fps=( ${(f)have} ); n=${#fps}
        agent="$n key"; (( n == 1 )) || agent+="s"
    else                                # exit 1 — agent is up but holds nothing
        agent="no keys"
    fi
    # hidden: the per-key lines below say what needs a hand
    # banner_log "ssh$note · $agent"

    for key in $SSH_KEYS; do
        name=${key:t}
        [[ -r $key ]] || { banner_log "ssh · $name · no key at ${key/#$HOME/~}"; continue }
        # "256 SHA256:x2/Eb39… comment (ED25519)" — bits, fingerprint and type
        # from the one call, so naming the key costs nothing extra. The
        # fingerprint is the only half that distinguishes these: every key here
        # carries the same comment.
        local -a id=( ${(z)"$(command ssh-keygen -lf $key.pub 2>/dev/null)"} )
        fp=${id[2]} type=${${id[-1]#\(}%\)}
        # separator folded in, so a key whose .pub is missing reads
        # "ssh · name · added" rather than growing an empty field
        tag="${(L)type}${fp:+ ${fp[1,14]}}"
        tag=${tag:+ · $tag}
        if [[ -n $fp && $have == *$fp* ]]; then
            banner_log "ssh · $name$tag · loaded"
        elif out=$(SSH_ASKPASS_REQUIRE=force SSH_ASKPASS=/usr/bin/false DISPLAY= \
                   command ssh-add $key 2>&1); then
            banner_log "ssh · $name$tag · added"
        elif ! command ssh-keygen -y -P "" -f $key >/dev/null 2>&1; then
            banner_log "ssh · $name$tag · needs passphrase"
        else
            banner_log "ssh · $name$tag · ssh-add failed"
            for line in ${(f)out}; do banner_log "ssh · $name · $line"; done
        fi
    done
    return 0
}

# ── info lines, right of the mascot ──
# %n = the real user, not a hardcoded name: a root shell sourcing this config
# (sudo -E, su -m) says "root", so the banner can't claim to be isg while the
# shell can write anywhere. The host is always THIS machine: on a box you
# sshed into, the one you landed on.
banner_info "%B%n%b@${HOST%%.*}"
typeset -g _banner_session=$(banner_session_info) _banner_ms= _banner_rc=
# addresses go on their own line under the identity, and only when there are
# any — a local login has no peer to name, so the banner stays three lines
_banner_net=$(banner_net_info)
[[ -n $_banner_net ]] && banner_info "$_banner_net"
unset _banner_net
