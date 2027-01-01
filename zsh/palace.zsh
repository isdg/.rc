# ============================================================
# palace.zsh — zsh wrappers for the palace notes vault
# ============================================================
# Sourced by ~/.rc/zsh/rc.d/15-aliases.zsh. The heavy lifting lives in the
# `plc` binary (installed by .rc/plc/plc.sh): it creates/resolves
# note files and prints their path. These wrappers just open that path in
# $EDITOR, and add fzf pickers for the notes of a kind and recent ones. The
# vault is whatever `plc config` names: $PALACE_DIR, else the vault line of
# ~/.plc/.plcrc.
#
# Commands, short alias on the left. Each opens its note in $EDITOR,
# creating it first if it does not exist yet; a new ds or ws shot opens
# typing past a blank line at its end, -o opens at the last one:
#   dl  daily [DD MM YY|YYYY]   daily note, today by default
#       daily +N | -N           the note N days ahead | back
#       daily --fold [DATE]     fold the ds -n shots into their day's note
#                               and list them, opening nothing:
#                               every day's up to today, or
#                               DATE's, a range too
#       daily -l | --last       fzf-pick a daily note | the last there is
#
#   wk  weekly [+N | -N]        this week's note, N weeks ahead | back
#       weekly --fold [+N|-N]   fold the ws -n shots into their week's
#                               note and list them, opening
#                               nothing: every week's up to this
#                               one, or that week's
#       weekly -l | --last      fzf-pick a weekly note | the last there is
#
#   ds  shot [-i TEXT] [-n|-p DIR|-H]
#                               timestamped block in the daily note, -i
#                               its text; -n a file beside the note,
#                               -p in DIR, -H with no header
#       shot -i TEXT [-o]       write it, not opened unless -o (-oi,
#                               -io TEXT the same)
#       shot -o | --last        the last shot, in its note
#       shot -l                 fzf-pick a shot, opened in its note
#   ws  [-i TEXT|-n|-H|-o|-l]   the same, in the weekly note (shot -w)
#
#   dd  [-x TEXT] [-t TAG]      a shot typed in a bar in the terminal, no
#                               editor: Enter saves it (plc bar); the disk
#                               copier is `command dd`
#   ww  [-x TEXT] [-t TAG]      the same, in the weekly note (plc bar -w)
#       dd -l | --last          the text of a daily note, fzf-picked or the
#                               last, changed in the bar (plc bar -e); ww,
#                               nn and mm do it for theirs
#
#   vv  [NAME | -w -n] [-o]     what you say, in the daily note or the note
#                               NAME: Enter stops; -w the weekly one, -n a
#                               +voice file, -o opens it (plc voice)
#       vv -f FILE              the speech in FILE
#       vv -i                   that in each recording synced to voice.inbox,
#                               in the note of its day (lists the notes)
#
#   nt  note NAME               NAME in the notes dir (plc add)
#       note -l | --last        fzf-pick a note there | the last changed
#   nn  [NAME] [-x TEXT] [-t TAG]
#                               a shot typed in dd's bar into that note,
#                               its name asked for first, found or made
#                               as nt does (plc bar -n)
#
#   pt  plctop                  TOP.md, the vault landing page (plc top)
#
#   td  todo [--last]           the last todo note
#       todo -n                 new todo note for this week
#       todo -l | -L NAME       fzf-pick a todo note | mark NAME last
#                               (no editor)
#
#   mu  murmur NAME             NAME as a murmur note, or the note of
#                               that name anywhere in the vault
#       murmur -l | --last      fzf-pick a murmur note | the last changed
#
#   ii                          the text of the last isg note, changed in
#                               dd's bar: Enter saves it (plc bar -e)
#   dt                          the same, of the last todo note
#       ii -l | dt -l           fzf-pick the note to change, which
#                               becomes the last
#   mm  [NAME]                  a murmur note typed in the bar, its name
#                               asked for first; the text of the one mu
#                               finds, to change (plc bar -k murmur)
#       mm -l                   fzf-pick the murmur note to change
#
#   ig  isg [--last]            the last isg note (isg0, isg1, …)
#       isg -n                  new isg note, the next number
#       isg -nf [N]             follow up N, or the last: isg<N>a, …
#       isg -l | NAME           fzf-pick an isg note | open NAME
#       isg -L NAME             mark NAME last (no editor)
#
#   rr  recent [-n N]           fzf-pick among the notes changed and the
#                               shots taken last, 100 or N, and open it at
#                               the shot (plc recent lists them); -x TEXT
#                               or -t TAG keeps those with +TEXT or @TAG
#
#   pd                          cd into the vault, stage it all, show the
#                               diff against HEAD
#
#   pc  plc cd [DIR]            cd into the vault, or DIR inside it
#
#   lr  plc lr [COMMAND]        today's ledger, or a ledger command: add,
#                               report, reg, ... (a plugin)
#
#       pst [DD [MM [YY]] | +N | -N] [-f FORMAT]
#                               bytes written (plc stat): a day lists its
#                               notes, - for a whole field draws a month
#                               (- MM YY) or a year (- - YY); -f grid,
#                               rows, plot, list or tsv
#       pst FROM .. TO          a range: each end a date or an amount
#                               back (3m, 2w, 30d), either left off
#
# daily, weekly, shot, note, todo -n and isg pass plc's creation flags
# through: -x TEXT appends a filename postfix, -t TAG seeds a @TAG
# link. For dl, wk, ds and ws, TEXT stamps a block in the day's or week's
# note instead, unless -n.
#
# plc itself prints paths and never opens an editor:
#   plc top                     print TOP.md's path, creating it
#
#   plc voice                   what you say into the daily note (a plugin)
#
#   plc graph | orphans         the link graph | notes with no links
#                               (plugins)
#
#   plc doctor [--fix]          check vault health, repair
#
#   plc config | init           vault path | scaffold the vault tree
#
#   plc help [COMMAND]          every command and its flags

# A process can't move its parent shell, so `plc cd` is answered here; every
# other call reaches the binary unchanged.
plc() {
   if [[ "$1" != cd ]]; then
      command plc "$@"
      return
   fi
   if (( $# > 2 )); then
      print -u2 "usage: plc cd [DIR]"
      return 2
   fi
   local vault
   vault=$(command plc config) || return
   cd -- "$vault${2:+/$2}"
}

# Open the note whose path plc prints, cd'd into the vault so the editor's
# working dir is the palace, running +CMD in it if given.
# Usage: _plc_edit [+CMD] plc <subcommand> [args...]
_plc_edit() {
   local -a cmd
   if [[ $1 == +* ]]; then
      cmd=("$1")
      shift
   fi
   local f
   f=$("$@") || return
   [ -n "$f" ] || return
   local vault
   vault=$(plc config) || return
   ( cd "$vault" && ${EDITOR:-nvim} "${cmd[@]}" "$f" )
}

# --fold writes into notes the shell need not open: plc lists them.
daily() {
   if [[ "$1" == -l || "$1" == --list ]]; then
      _plc_edit _plc_picked daily
   elif (( ${@[(I)--fold]} )); then
      plc daily "$@"
   else
      _plc_edit plc daily "$@"
   fi
}
weekly() {
   if [[ "$1" == -l || "$1" == --list ]]; then
      _plc_edit _plc_picked weekly
   elif (( ${@[(I)--fold]} )); then
      plc weekly "$@"
   else
      _plc_edit plc weekly "$@"
   fi
}
note() {
   if [[ "$1" == -l || "$1" == --list ]]; then
      _plc_edit _plc_picked add
   else
      _plc_edit plc add "$@"
   fi
}
# `plctop`, not `top`, so the landing page doesn't shadow the system `top`.
plctop() { _plc_edit plc top; }

# shot -i TEXT writes the shot and prints its path, -o opens it too; -o
# alone, or --last, opens the note at the last shot (in -p's dir, if given),
# and -l at the one picked. -o bundles with -H and -i in any order (-oi, -io,
# -Hoi), so -io is not inline text "o".
shot() {
   case "$*" in
      -l|--list)               recent -k ds -n 10000; return ;;
      -w\ -l|-w\ --list|-wl)   recent -k ws -n 10000; return ;;
   esac
   local -a args
   local a open=0
   for a in "$@"; do
      if [[ $a == --last ]]; then
         open=1
      elif [[ $a == -*o* && ${a#-} != *[^Hio]* ]]; then
         open=1
         [[ $a == *H* ]] && args+=(-H)
         [[ $a == *i* ]] && args+=(-i)
      else
         args+=("$a")
      fi
   done
   local inline=${args[(I)(-i*|--inline*)]}
   if (( inline && ! open )); then
      plc shot "${args[@]}"
   elif (( open && ! inline )); then
      local last
      last=$(plc shot --last --line "${args[@]}") || return
      _plc_edit "+${last%%$'\t'*}" print -r -- "${last#*$'\t'}"
   elif (( open )); then
      # The shot just written ends its note.
      _plc_edit + plc shot "${args[@]}"
   else
      # A new shot is typed in past a blank line (nvim/lua/palace.lua).
      _plc_edit "+lua require('palace').append()" plc shot "${args[@]}"
   fi
}

# The dir plc SUB -l names its notes in.
_plc_dir() { plc config "${1/#%add/notes}"; }

# fzf-pick a note of plc SUB -l, in its order, previewed; prints its name.
# Usage: _plc_pick SUB
_plc_pick() {
   local dir
   local -a shown
   # A daily note's YYYY/MM/ says no more than its name.
   [[ $1 == daily ]] && shown=(--delimiter=/ --with-nth=-1)
   # Preview by path: `plc isg {}` would mark every previewed note last.
   dir=$(_plc_dir "$1") || return
   # plc todo -l leads each name with four columns, a * in them for the last.
   plc "$1" -l | sed 's/^  [* ] //' \
      | fzf --prompt="$1 > " --no-sort "${shown[@]}" \
      --preview "bat --color=always --style=plain ${(q)dir}/{} 2>/dev/null \
         || cat ${(q)dir}/{} 2>/dev/null" \
      --preview-window 'down:70%'
}

# The path of the note of plc SUB -l picked in fzf.
_plc_picked() {
   local pick
   pick=$(_plc_pick "$1") && [[ -n $pick ]] || return
   print -r -- "$(_plc_dir "$1")/$pick"
}

# plc todo takes no name, so the pick is marked last, for plc todo to print.
_todo_pick() {
   local pick
   pick=$(_plc_pick todo) && [[ -n $pick ]] || return
   plc todo -L "$pick" >/dev/null
}

# todo [-n|-l|-L NAME|--last] manage todo notes
#   -l / --list           : fzf-pick an existing note and open it
#   -L NAME               : mark NAME last — no editor
#   -n / --last / (none)  : create new / open last — opens in $EDITOR
todo() {
   case "$1" in
      -l|--list) _todo_pick && _plc_edit plc todo ;;
      -L|--mark) plc todo "$@" ;;
      *)         _plc_edit plc todo "$@" ;;
   esac
}

# murmur -l | NAME   manage murmur notes
#   -l   : fzf-pick an existing note (by recency) and open it
#   NAME : open NAME, as plc murmur resolves it; no NAME is plc's error
murmur() {
   if [[ "$1" == -l || "$1" == --list ]]; then
      local pick
      pick=$(_plc_pick murmur) && [[ -n $pick ]] || return
      _plc_edit plc murmur -n "$pick"
   else
      _plc_edit plc murmur "$@"
   fi
}

# isg [-l|--list | -n|--new [-f|--follow [N]] | NAME]
#   (none)               : open the last note plc created or opened
#   -n / --new           : create the next enumerated note and open it
#   -nf / -n --follow [N]: follow up note N (or the last) → isg<N>a, isg<N>b, …
#   -l / --list          : fzf-pick an existing note (by recency) and open it
#   NAME                 : open an existing note by basename
isg() {
   if [[ "$1" == -l || "$1" == --list ]]; then
      local pick
      pick=$(_plc_pick isg) && [[ -n $pick ]] || return
      _plc_edit plc isg "$pick"
   elif [[ "$1" == -L || "$1" == --mark ]]; then
      plc isg "$@"
   else
      _plc_edit plc isg "$@"
   fi
}

# recent [-n N] [-x TEXT] [-t TAG]   fzf-pick among the notes changed and
#                                    shots taken last
recent() {
   (( ${@[(I)(-n|--number)*]} )) || set -- -n 100 "$@"
   local rows pick
   rows=$(plc recent -f tsv "$@") || return
   [ -n "$rows" ] || return 0
   # A row is time, type, name, path, line and the shot's text.
   pick=$(fzf --prompt='recent > ' --no-sort --no-hscroll \
      --delimiter='\t' --with-nth='{1}  {2}  {3}  {6}' \
      --preview 'bat --color=always --style=plain --highlight-line {5} {4} \
         2>/dev/null || cat {4} 2>/dev/null' \
      --preview-window 'down:70%:+{5}/3' <<< "$rows") || return
   local -a row at
   row=("${(@ps:\t:)pick}")
   (( row[5] > 1 )) && at=("+$row[5]")
   _plc_edit "${at[@]}" print -r -- "$row[4]"
}

# pst [stat args]   the bytes written, `plc stat` (read-only: prints):
#     pst              today's notes     pst -              this month
#     pst 27 09 25     2025-09-27's      pst - 12 25        Dec 2025
#     pst - - 25       2025              pst - - -f plot    this year, plotted
#     pst -1           yesterday's
#     pst 3m ..        last 3 months     pst - 09 .. - 11   Sep to Nov
#     pst 2w ..        last 2 weeks      pst .. - 03        Jan to Mar
pst() { plc stat "$@"; }

pd() { plc cd && git add . && git diff HEAD; }

# Short aliases (functions so they resolve in non-interactive shells too)
dl() { daily "$@"; }
wk() { weekly "$@"; }
ds() { shot "$@"; }
ws() { shot -w "$@"; }
# Change the text of a note of plc SUB in the bar: the one picked with -l,
# or the last with --last. Usage: _plc_change SUB -l|--last [bar args...]
_plc_change() {
   local f
   if [[ "$2" == --last ]]; then
      f=$(plc "$1" --last) || return
   else
      f=$(_plc_picked "$1") || return
   fi
   plc bar -e "$f" "${@:3}"
}
# dd shadows the system's disk copier (dd if=… of=…, man dd): run that as
# `command dd` or /bin/dd. Scripts and sudo dd get it anyway.
dd() {
   case "$1" in
      -l|--list|--last) _plc_change daily "$@" ;;
      *)                plc bar "$@" ;;
   esac
}
(( $+functions[compdef] )) && compdef -d dd
ww() {
   case "$1" in
      -l|--list|--last) _plc_change weekly "$@" ;;
      *)                plc bar -w "$@" ;;
   esac
}

# vv is plc voice, printing the note the text went to; -o opens it there, at
# its end, and bundles with plc's own flags (-wo, -ox TEXT). -i may print
# many notes, and opens none.
vv() {
   local -a args
   local open=0 inbox=0 flags value
   while (( $# )); do
      flags=${1#-}
      if [[ $1 == -- ]]; then
         args+=("$@")
         break
      elif [[ $1 == --(postfix|tag|file) ]]; then
         args+=("${@[1,2]}")
         (( $# > 1 )) && shift
      elif [[ $1 == -?* && ${flags%%[xtf]*} != *[^wnio]* ]]; then
         # Past -x, -t or -f the rest of the word is its value, or the next.
         value=${flags#${flags%%[xtf]*}}
         flags=${flags%%[xtf]*}
         [[ $flags == *o* ]] && open=1
         [[ $flags == *i* ]] && inbox=1
         flags=${flags//o}$value
         [[ -n $flags ]] && args+=("-$flags")
         if (( $#value == 1 && $# > 1 )); then
            args+=("$2")
            shift
         fi
      else
         [[ $1 == --inbox ]] && inbox=1
         args+=("$1")
      fi
      shift
   done
   if (( open && ! inbox )); then
      _plc_edit + plc voice "${args[@]}"
   else
      plc voice "${args[@]}"
   fi
}
nt() { note "$@"; }
nn() {
   case "$1" in
      -l|--list|--last) _plc_change add "$@" ;;
      *)                plc bar -n "$@" ;;
   esac
}
# In the bar rather than the editor, the note ig, td or mu opens.
ii() {
   local f pick
   if [[ "$1" == -l || "$1" == --list ]]; then
      pick=$(_plc_pick isg) && [[ -n $pick ]] || return
      shift
   elif [[ "$1" == --last ]]; then
      shift
   fi
   f=$(plc isg $pick) && plc bar -e "$f" "$@"
}
dt() {
   local f
   if [[ "$1" == -l || "$1" == --list ]]; then
      _todo_pick || return
      shift
   elif [[ "$1" == --last ]]; then
      shift
   fi
   f=$(plc todo) && plc bar -e "$f" "$@"
}
mm() {
   if [[ "$1" == -l || "$1" == --list ]]; then
      local pick
      pick=$(_plc_pick murmur) && [[ -n $pick ]] || return
      plc bar -k murmur "$pick"
   elif [[ "$1" == --last ]]; then
      _plc_change murmur "$@"
   else
      plc bar -k murmur "$@"
   fi
}
pt() { plctop "$@"; }
td() { todo "$@"; }
mu() { murmur "$@"; }
ig() { isg "$@"; }
rr() { recent "$@"; }
pc() { plc cd "$@"; }
lr() { plc lr "$@"; }
