# startup banner: mascot · status lines · quiet logs
#
#          v q₀
#   ┄┬─┬─┬─┬─┬─┬┄      Darwin 25.6.0 (isg@zsh) (ttys004)
#   ┄┤0│1│1│0│1├┄      .rc 0.11.0 77 ms
#   ┄┴─┴─┴─┴─┴─┴┄      Wed 11 Jun 2026 20:42
#   δ(q₀,0)=⟨B,1,R⟩
#
#     $ tm   default:9*                       (rc*)
#     $ cc   [!] 1  [*] 2  [=] 6              (default:9)
#     $ cx   [=] 2                            (default:2)
#     $ fx   [*] 1                            (default:1)
#     $ pr   [!] 1  [✓] 4                     (2h)
#     $ ssh  delos-new ed25519 SHA256:x2/Eb39 (loaded)
#
# A line above the date says where a session came from, when it is remote
# or under sudo: "sudo from isg, ssh from zsh (100.70.55.75)".
#
# Modes
#   BANNER_MODE holds words from three independent choices; unset, it is
#   'tiny nomascot nologs'. A set value replaces that default, so full,
#   which hides nothing, draws all of the banner above. Set it in
#   ~/.zshrc.local; `rcbanner mini` previews one.
#
#   size       full (when none is given), mini or tiny; the smallest wins
#     full     the mascot beside the info lines, as above
#     mini     the mascot's head and its δ beside them, without the date
#     tiny     the head with the symbol it reads, without the date or the
#              blank line above
#   nomascot   the mascot's place goes to $_, in the prompt's directory blue,
#              or to a red #_ for root
#   logs       paired with short (the default) or long; short beats long, and
#              the word logs itself may be left out
#     short    tm and pr on one line each, cc, cx and fx on one per tmux
#              server
#     long     tm a line per client, cc, cx and fx one per session, pr one
#              per repo
#   nologs     no logs, whatever else is given
#   off        nothing at all
#
#   The log funcs run in every mode, off too: their side effects
#   (ssh-agent) still matter.
#
#   BANNER_MODE='nomascot nologs'
#
#     $_  Darwin 25.6.0 (isg@zsh) (ttys004)
#         .rc 0.11.0 77 ms
#         Wed 11 Jun 2026 20:42
#
#   BANNER_MODE='mini nologs'
#
#     v q₀  δ(q₀,0)=⟨B,1,R⟩  Darwin 25.6.0 (isg@zsh) (ttys004)
#                            .rc 0.11.0 77 ms
#
#   BANNER_MODE='tiny nologs'
#
#   v (q₀,0)  Darwin 25.6.0 (isg@zsh) (ttys004)
#             .rc 0.11.0 77 ms
#
#   BANNER_MODE='tiny nomascot nologs' (the default)
#
#   $_  Darwin 25.6.0 (isg@zsh) (ttys004)
#       .rc 0.11.0 77 ms
#
#   Without nologs, each keeps its logs below, as the banner above does.
#
# Interface
#   banner_info "text"        add a status line, shown right of the mascot
#                             (prompt escapes allowed: %B %F{..} %~ %D{..} ...)
#   BANNER_LOG_FUNCS=( ... )  registry of log funcs, run in order by render —
#                             each func holds one log message (below)
#   banner_log  [label] "text"
#                             add a dim log line, shown below the banner;
#                             labels are padded, so the texts line up,
#                             and so does the (...) or {...} that ends a
#                             text; it continues below past three items or
#                             100 columns
#   banner_run  cmd ...       run a noisy command, demoting its output to logs
#   banner_render             consume the registry and draw — call once, last
#   rcbanner [modes]          redraw it now in BANNER_MODE's words (default
#                             full), e.g. to see the date and logs in tiny;
#                             with week, once per day, Monday to Sunday
#   rcs [short|long]          redraw it in BANNER_MODE's own words, logs
#                             shown, in the form given if any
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
banner_log()  { _banner_log_lines+=("${(pj:\t:)argv}") }

# A subshell, so the re-source and the log funcs' exports stay out of this
# shell. The time is this shell's own startup plus the redraw: about what a
# startup in these modes costs, the work both share counted twice.
#
# week keeps the startup time alone. It leaves out the logs, which are not the
# day's, and dates each frame from that day's noon, so a DST change in the
# week can't shift it a day.
rcbanner() {
    (
        # unset, not emptied: .zshrc types it a float, which reads "" as 0
        unset _BANNER_T0
        _banner_startup_ms=$_banner_ms
        if [[ -n $_banner_ms ]] && (( ! $argv[(Ie)week] )); then
            zmodload zsh/datetime
            typeset -gF _BANNER_T0=$(( EPOCHREALTIME - _banner_ms / 1000. ))
        fi
        source ${ISGRC:-$HOME/.rc}/zsh/banner.zsh
        local mode=${(j: :)argv:#week}
        if (( ! $argv[(Ie)week] )); then
            BANNER_MODE=${mode:-full} banner_render
        elif zmodload zsh/datetime 2>/dev/null; then
            local d dow hour now day
            strftime -s dow '%u' $EPOCHSECONDS
            strftime -s hour '%H' $EPOCHSECONDS
            strftime -s now '%H:%M' $EPOCHSECONDS
            info_date() { _banner_dated && banner_info "$day $now" }
            BANNER_LOG_FUNCS=( info_system info_shell info_origin info_date )
            for d in {1..7}; do
                __isg::beaver_mascot $d
                strftime -s day '%a %d %b %Y' \
                    $(( EPOCHSECONDS + (d - dow) * 86400 + (12 - hour) * 3600 ))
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
    # short beats long, so a form asked for here must replace the configured
    (( $# )) && mode=( ${mode:#(short|long)} )
    rcbanner ${mode:#nologs} "$@"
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

_banner_is_root() { [[ $USER == root ]] || (( EUID == 0 )) }

banner_render() {
    # the lines carry names from git, tmux and hosts: never run a $(...)
    setopt localoptions no_prompt_subst
    local -i i rows width body nomascot ms off=${BANNER_INFO_OFFSET:-1}
    local -a psvar
    local -i limit=100 room n
    local fn mascot info line head label text accent pad='  ' item part
    local open close
    local -a parts
    local -a mode=( ${=BANNER_MODE:-tiny nomascot nologs} )
    {
        # consume the log registry — funcs run in the current shell, so
        # exports they make (e.g. SSH_AUTH_SOCK) persist in the session
        for fn in "${BANNER_LOG_FUNCS[@]}"; do
            (( $+functions[$fn] )) && $fn
        done
        # read only now, so the time holds whatever the funcs above cost
        _banner_ms=$_banner_startup_ms
        if [[ -n $_BANNER_T0 ]]; then
            ms=$(( (EPOCHREALTIME - _BANNER_T0) * 1000 ))
            _banner_ms=$ms
        fi
        psvar=( $_banner_ms )
        (( ${mode[(Ie)off]} )) && return 0
        (( nomascot = ${mode[(Ie)nomascot]} ))
        accent="%F{${BANNER_ACCENT:-244}}"
        if (( ${mode[(Ie)tiny]} )); then pad=; else print; fi
        if (( nomascot || ${mode[(Ie)tiny]} || ${mode[(Ie)mini]} )); then
            if (( nomascot )); then
                # the prompt's directory colour (isg.zsh-theme), so it
                # follows tt; root's is its caret
                head='$_' mascot='%B%F{blue}$_%f%b'
                _banner_is_root && head='#_' mascot='%B%F{red}#_%f%b'
            else
                head=${(j: :)${=_banner_mascot[1]}}
                if (( ${mode[(Ie)tiny]} )); then
                    head=${_banner_head:-$head}
                else
                    head+="  ${_banner_mascot[-1]}"
                fi
                mascot="${accent}${head}%f"
            fi
            print -P -- "${pad}${mascot}  ${_banner_info_lines[1]}"
            for line in "${(@)_banner_info_lines[2,-1]}"; do
                print -P -- "${pad}${(l:${#head}+2:)}${line}"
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
            for line in "${_banner_log_lines[@]}"; do
                label=${line%%$'\t'*} text=${line#*$'\t'}
                [[ $label != $line ]] || continue
                (( ${#label} > width )) && width=${#label}
                case $text in
                    *' ('*')') text=${text% \(*} ;;
                    *' {'*'}') text=${text% \{*} ;;
                    *) continue ;;
                esac
                (( ${#text} > body )) && body=${#text}
            done
            (( COLUMNS && COLUMNS < limit )) && limit=COLUMNS
            # what "    $ ", the label, the text and the brackets leave
            room=$(( limit - width - body - 11 ))
            for line in "${_banner_log_lines[@]}"; do
                label=${line%%$'\t'*} text=${line#*$'\t'} parts=()
                if [[ $label != $line ]]; then
                    open= close=
                    case $text in
                        *' ('*')') open='(' close=')' ;;
                        *' {'*'}') open='{' close='}' ;;
                    esac
                    if [[ -n $open ]]; then
                        part= n=0
                        for item in "${(@s:, :)${text##* "$open"}%"$close"}"; do
                            if (( n == 3 || n && $#part + 2 + $#item > room ))
                            then
                                parts+=( "$part" ) part= n=0
                            fi
                            part+="${part:+, }$item"
                            (( ++n ))
                        done
                        parts+=( "$part" )
                        text="${(r:body:)${text% "$open"*}}"
                        text+=" $open$parts[1]$close"
                    fi
                    line="${(r:width:)label}  $text"
                fi
                print -P -- "    \$ ${line//\%/%%}"
                for part in "${(@)parts[2,-1]}"; do
                    line="$open$part$close"
                    print -P -- "${(l:width+body+9:)}${line//\%/%%}"
                done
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
# The info_* funcs feed the info lines beside the mascot instead, in this
# order.

BANNER_LOG_FUNCS=(
    info_system
    info_shell
    info_origin
    info_date
    log_tmux
    log_agents
    log_pr
    log_ssh
)

# The system, user@host and terminal, as `uname` and `who` write them. %n is
# the real user: a root shell sourcing this config (sudo -E, su -m) says root.
# %m is this machine, so on a box you sshed into, the one you landed on.
# uname because $OSTYPE is the system zsh was built on.
info_system() {
    local -a mode=( ${=BANNER_MODE:-tiny nomascot nologs} )
    (( ${mode[(Ie)off]} )) && return 0
    banner_info "$(command uname -sr) (%n@%m)${TTY:+ (%y)}"
}

# .rc version + startup time, e.g. ".rc 0.11.0 61 ms"; the version in the
# mascot's grey.
# %1v is the time, which banner_render fills in once every func has run: from
# _BANNER_T0 (.zshrc, rcbanner), else the one week kept, else dropped. The
# version is dropped too if VERSION is unreadable. $(<file) reads it without a
# fork.
info_shell() {
    local rc
    [[ -n $ISGRC && -r $ISGRC/VERSION ]] && rc=$(<$ISGRC/VERSION)
    banner_info ".rc${rc:+ %F{${BANNER_ACCENT:-244}\}$rc%f}%(1V. %1v ms.)"
}

# The prompt's top line sits right under tiny and mini, with the date.
_banner_dated() {
    local -a mode=( ${=BANNER_MODE:-tiny nomascot nologs} )
    (( ! ${mode[(Ie)tiny]} && ! ${mode[(Ie)mini]} ))
}
info_date() { _banner_dated && banner_info "%D{%a %d %b %Y %H:%M}" }

# The ssh origin recovered from utmp, computed at most once.
#
# sudo is the hard case for info_origin below. `Defaults env_reset` wipes
# SSH_CONNECTION *and* SSH_TTY, so a root shell on a remote box inherits
# nothing and naive code falls through to "local" — the one claim that is
# certainly false there. The environment cannot be trusted back into place
# either: those variables are plain strings, so `SSH_CONNECTION="..." sudo -s`
# would forge the line. utmp is the answer instead — sshd wrote the entry at
# login, sudo cannot touch it, and `who -m` reads the one for the tty on stdin.
# The parenthesised field is the origin; a local login has none, and a tmux
# pane has no utmp entry at all on darwin, so both yield "" and the caller
# falls back to saying nothing rather than guessing.
#
# The probe costs a fork, so info_origin gates it on SUDO_USER, which sudo sets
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

# Where the session came from, nothing for your own local shell:
#
#     ssh from isg-darwin-sigma (100.70.55.75)
#     ssh from 203.0.113.7               a peer without a name
#     ssh                                sshd saw no address (Lima's vsock)
#     sudo from isg, ssh from 100.70.55.75
#
# $SSH_CONNECTION starts with the client's address, so this forks nothing.
# Under sudo only Tailscale names the peer: sudo -E would carry a forged
# ISG_SSH_FROM through.
info_origin() {
    local ssh addr REPLY
    local -i trusted=$(( ! ${#SUDO_USER} ))
    local -a conn seg
    [[ -n $SUDO_USER ]] && seg+=( "sudo from $SUDO_USER" )
    if [[ -n $SSH_CONNECTION || -n $SSH_TTY ]]; then
        conn=( ${=SSH_CONNECTION} )
        ssh=ssh addr=${conn[1]:#UNKNOWN}
    elif [[ -n $SUDO_USER ]]; then
        addr=$(_banner_sudo_origin)
        ssh=${addr:+ssh}
    fi
    if [[ -n $ssh ]]; then
        if _banner_peer_name "$addr" $trusted; then
            ssh+=" from $REPLY${addr:+ ($addr)}"
        else
            ssh+=${addr:+ from $addr}
        fi
        seg+=( $ssh )
    fi
    (( ${#seg} )) && banner_info "${${(j:, :)seg}//\%/%%}"
    return 0
}

# reply: the sockets of the live tmux servers. Dead ones pile up by the dozen
# and asking tmux costs a fork each, so connect to them from zsh instead.
_banner_tmux_socks() {
    local sock REPLY
    reply=()
    zmodload zsh/net/socket || return
    for sock in ${TMUX_TMPDIR:-/tmp}/tmux-${UID}/*(=N); do
        zsocket $sock 2>/dev/null || continue
        exec {REPLY}>&-
        reply+=( $sock )
    done
}

# tmux, one laconic line — the whole server picture as slug:sessions, with the
# attached sessions in brackets at its end, each with its server, e.g.
# "tm  a:1 default:9* misc:4 (default:rc*, misc:work*)". With nothing attached
# there is no bracket at all.
# Every socket in $TMUX_TMPDIR/tmux-$UID is one server; a stale one answers
# nothing and is skipped, so only live servers are listed, socket order.
# list-sessions prints a client count per session — 0 means detached, and a
# session held by two windows scores two stars: "default:9 (rc**)".
# A client attached over ssh spends a "#" instead, so "misc*#" is one local
# window plus one remote one and "work#" is a session nobody here is watching.
# The server this very shell sits in gets a star too, "default:10*",
# so the picture says which of several servers you are actually inside.
# $TMUX is "<socket>,<pid>,<session>"; both sides go through :A because
# /tmp is a symlink on darwin and the glob and $TMUX spell it differently.
# Silent when tmux is absent or no server is alive.
# Skipped when no log is shown: every live socket costs a fork.
#
# Remoteness is not a tmux fact: none of the #{client_*} formats expose the
# peer, so it comes from utmp the same way info_origin gets it — match
# #{client_tty} against `who`, whose parenthesised field is the origin. That
# costs one fork for `who` plus one list-clients per live server, so the whole
# lookup is skipped when `who` shows nobody logged in from elsewhere, which is
# every ordinary local login: one fork, and both the "#" and the per-host lines
# below stay quiet.
log_tmux() {
    local -a mode=( ${=BANNER_MODE:-tiny nomascot nologs} )
    (( ${mode[(Ie)nologs]} || ${mode[(Ie)off]} )) && return 0
    (( $+commands[tmux] )) || return 0
    local -i long=$(( ${mode[(Ie)long]} && ! ${mode[(Ie)short]} ))
    local sock line mark here self tty sess host
    local fmt=$'#{client_tty}\t#{client_session}\t'
    fmt+='#{window_index}:#{window_name}'
    local -a sessions attached servers clients reply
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
    _banner_tmux_socks
    for sock in $reply; do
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
                sess="${sock:t}:$sess"
                [[ ,${rsess[$host]}, == *,$sess,* ]] \
                    || rsess[$host]+="${rsess[$host]:+,}$sess"
            done
        fi
        self=""
        [[ -n $here && ${sock:A} == $here ]] && self="*"
        servers+=( "${sock:t}:${#sessions}${self}" )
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
            attached+=( "${sock:t}:${sess}${(l:n-r::*:)}${(l:r::#:)}" )
        done
        if (( long )); then
            # tty, server, "session window" — tabs, as names may hold spaces
            for line in ${(f)"$(command tmux -S $sock list-clients \
                -F $fmt 2>/dev/null)"}; do
                tty=${${line%%$'\t'*}:t} line=${line#*$'\t'}
                host=${origin[$tty]}
                clients+=( "$tty"$'\t'"${sock:t}"$'\t'"${line/$'\t'/ }"
                           "${host:+ from $host}" )
            done
        fi
    done
    (( ${#servers} )) || return 0
    (( long )) || mark=${(j:, :)attached}
    banner_log tm "${(j: :)servers}${mark:+ ($mark)}"
    if (( long )); then
        # pairs: "tty<TAB>server<TAB>session window", then " from host" or ""
        for line host in "${clients[@]}"; do
            tty=${line%%$'\t'*} line=${line#*$'\t'}
            banner_log tm "$tty ${line/$'\t'/:}$host"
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
        banner_log tm "${rsess[$host]//,/, } from $host"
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

# Claude Code, Codex and fx panes by state in orchbus's marks, worst first: a
# line per agent and tmux server with its total, e.g.
# "cc  [!] 2  [*] 1  [=] 9 (default:12)"; long adds a line per session holding
# panes, its bracket a {...}.
# orchbus scans only the server in $TMUX, at ~70 ms, a whole startup budget,
# so it is skipped when no log is shown.
log_agents() {
    local -a mode=( ${=BANNER_MODE:-tiny nomascot nologs} )
    (( ${mode[(Ie)nologs]} || ${mode[(Ie)off]} )) && return 0
    (( $+commands[orchbus] && $+commands[jq] )) || return 0
    local -a marks=( '[!]' '[?]' '[*]' '[=]' '[o]' '[.]' ) rows reply
    local -A panes
    local sock sess agent REPLY
    local -i n
    local -i long=$(( ${mode[(Ie)long]} && ! ${mode[(Ie)short]} ))
    _banner_tmux_socks
    for sock in $reply; do
        panes[$sock]=$(TMUX=$sock,0,0 command orchbus scan --json \
            2>/dev/null | command jq -r '.[]
                 | "\(.agent)\t\(.window | sub(":[0-9]+$"; ""))\t\(.glyph)"')
    done
    for agent in CC CX FX; do
        for sock in $reply; do
            rows=( ${(M)${(f)panes[$sock]}:#$agent$'\t'*} )
            rows=( ${rows#*$'\t'} )
            (( ${#rows} )) || continue
            _banner_tally '' $marks
            banner_log ${(L)agent} "$REPLY (${sock:t}:${#rows})"
            (( long )) || continue
            for sess in ${(u)rows%%$'\t'*}; do
                _banner_tally "$sess" $marks
                n=${#${(M)rows:#"$sess"$'\t'*}}
                banner_log ${(L)agent} "$REPLY {$sess:$n}"
            done
        done
    done
    return 0
}

# Open PRs by state in the pr picker's marks, worst first, and the list's
# age, e.g. "pr  [!] 2  [c] 1  [✓] 5 (2h)"; long gives a line per repo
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
    local -i long=$(( ${mode[(Ie)long]} && ! ${mode[(Ie)short]} ))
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
    if (( ! long )); then
        banner_log pr "$REPLY ($age)"
        return 0
    fi
    for repo in ${(u)rows%%$'\t'*}; do
        _banner_tally "$repo" $marks
        lines+=( "$REPLY" "${repo:t}" )
        (( ${#REPLY} > w )) && w=${#REPLY}
    done
    for seg repo in "${lines[@]}"; do
        banner_log pr "${(r:w:)seg}  $repo${age:+ ($age)}"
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
        (( ${#SSH_KEYS} )) || { banner_log ssh "no agent"; return 0 }
        eval "$(command ssh-agent -s)" >/dev/null 2>&1
        have=$(command ssh-add -l 2>/dev/null); st=$?
        (( st == 2 )) && { banner_log ssh "unreachable"; return 0 }
        # a flag, not $SSH_AGENT_PID: that variable is often already exported
        # by an agent started long ago, and a reused agent must not claim it
        # has just been started
        note=" (started, pid $SSH_AGENT_PID)"
    fi
    if (( st == 0 )); then
        local -a fps=( ${(f)have} ); n=${#fps}
        agent="$n key"; (( n == 1 )) || agent+="s"
    else                                # exit 1 — agent is up but holds nothing
        agent="no keys"
    fi
    # hidden: the per-key lines below say what needs a hand
    # banner_log ssh "$agent$note"

    for key in $SSH_KEYS; do
        name=${key:t}
        if [[ ! -r $key ]]; then
            banner_log ssh "$name (no key at ${key/#$HOME/~})"
            continue
        fi
        # "256 SHA256:x2/Eb39… comment (ED25519)" — bits, fingerprint and type
        # from the one call, so naming the key costs nothing extra. The
        # fingerprint is the only half that distinguishes these: every key here
        # carries the same comment.
        local -a id=( ${(z)"$(command ssh-keygen -lf $key.pub 2>/dev/null)"} )
        fp=${id[2]} type=${${id[-1]#\(}%\)}
        # space folded in, so a key whose .pub is missing reads "name (added)"
        tag="${(L)type}${fp:+ ${fp[1,14]}}"
        tag=${tag:+ $tag}
        if [[ -n $fp && $have == *$fp* ]]; then
            banner_log ssh "$name$tag (loaded)"
        elif out=$(SSH_ASKPASS_REQUIRE=force SSH_ASKPASS=/usr/bin/false DISPLAY= \
                   command ssh-add $key 2>&1); then
            banner_log ssh "$name$tag (added)"
        elif ! command ssh-keygen -y -P "" -f $key >/dev/null 2>&1; then
            banner_log ssh "$name$tag (needs passphrase)"
        else
            banner_log ssh "$name$tag (ssh-add failed)"
            for line in ${(f)out}; do banner_log ssh "$name: $line"; done
        fi
    done
    return 0
}

typeset -g _banner_ms=
