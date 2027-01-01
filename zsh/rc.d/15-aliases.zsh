# After 13-git and 14-dirs, so the aliases here win over theirs.
alias n='nvim'
alias n.='nvim .'
# nvim on its <leader>f picker, as :Files calls it; cancelling quits nvim.
nf() {
  local quit='{"exit": {code -> code ? execute("cquit " . code) : 0}}'
  nvim -c "call fzf#vim#files('', fzf#vim#with_preview($quit))"
}
alias t='tig'
alias ts='tig status'
alias v='vim'
alias v.='vim .'
alias c='claude'
alias cx='codex'
# codex in a new ~/<repo>-<word>-<hex>, which `codex --worktree` can't name.
# The lock keeps worktree.sh gc, blind to Codex sessions, off a live one.
cxw() {
  local dir hook="${CODEX_HOME:-$HOME/.codex}/hooks/worktree.sh"
  dir="$(jq -n --arg cwd "$PWD" '{cwd: $cwd}' | bash "$hook" create)" ||
    return
  git -C "$dir" worktree lock --reason 'codex is running' "$dir" || return
  {
    codex -C "$dir" "$@"
  } always {
    git -C "$dir" worktree unlock "$dir"
  }
}
alias tm='tmux'
alias s='rcs'  # state, status: the banner with its logs
(( $+commands[rcctl] )) && alias rc='rcctl' || alias rc='rcs'
alias ob='obp'   # agent plane for triaging Claude Code sessions
# oui tints its heatmaps for the terminal's background. The mode file is
# read at each run, not at startup, so tc needs no new shell.
oui() {
  local mode=light file="${XDG_CONFIG_HOME:-$HOME/.config}/isg/theme"
  [[ -r $file ]] && mode="$(<$file)"
  OUI_THEME=$mode command oui "$@"
}
ost() { oui stat "$@"; }  # oui's recorded tests, as pst is plc stat
# toggle light/dark, and list each app's switch
alias tc='bash "${ISGRC:-$HOME/.rc}/sh/toggle_theme.sh"'
alias ttd='tc'  # an older name
alias wx='bash "${ISGRC:-$HOME/.rc}/sh/padding.sh" x'  # ghostty padding-x
alias wy='bash "${ISGRC:-$HOME/.rc}/sh/padding.sh" y'  # ghostty padding-y
alias rcversion='bash "${ISGRC:-$HOME/.rc}/sh/rcversion.sh"'
alias rctime='bash "${ISGRC:-$HOME/.rc}/sh/rctime.sh"'

# gjobs — cross-terminal "jobs". The `jobs` builtin only sees the current
# shell's job table, so this shows every terminal-attached process grouped by
# tty, then every tmux pane across all sockets (each pane = a shell + the
# command it's running). `ps -x` is your processes; `??` (no tty) rows are
# filtered out.
gjobs() {
  echo "── your processes by terminal ──────────────────────────────"
  ps -xo tty,pid,pgid,stat,command | awk 'NR==1 || $1 != "??"' | { read -r h; echo "$h"; sort; }
  echo
  echo "── tmux panes (all sockets) ────────────────────────────────"
  local dir="${TMUX_TMPDIR:-/tmp}/tmux-$(id -u)" sock found=0
  for sock in "$dir"/*(=N); do
    tmux -L "${sock:t}" list-panes -a \
      -F "  [${sock:t}] #{session_name}:#{window_index}.#{pane_index}  #{pane_pid}  #{pane_current_command}" \
      2>/dev/null && found=1
  done
  (( found )) || echo "  (no tmux sockets / servers)"
}

# gh pages through git's pager, so `gh pr diff` looks like `git diff`. delta
# passes non-diff output through untouched and pages with .gitconfig's less -RFX.
export GH_PAGER=delta

alias gps='gh pr status'

# gh/glamour markdown theme. Inside tmux the OSC 11 background-colour query is
# answered by tmux itself (with its dark default) rather than reaching the outer
# terminal, so glamour's `auto` style renders dark in a light terminal even with
# allow-passthrough on. Pin the style to our light/dark marker instead — its
# values (`light`/`dark`) are glamour's own style names. Open a new shell after
# toggle_theme.sh flips the marker to follow it.
export GLAMOUR_STYLE=$ISG_THEME_MODE

# k9s: force a terminfo entry its TUI library can actually use, but only inside
# tmux. Outside tmux k9s renders the skin exactly; inside it, everything came out
# blue-grey.
#
# Measured rather than guessed: the body background sampled as #bcc0cc and the
# selected row as #456eff. Those are palette indexes 15 and 12 — i.e. the skin's
# #fafafa and #007acc quantized to the nearest of the standard 16 ANSI colours,
# with Ghostty then painting those two slots from our own ramp (theme/palette.sh
# ISG_ANSI_15 / ISG_ANSI_12). So k9s was emitting 16-colour output, which is also
# why the wash looked blue rather than plain grey.
#
# The cause is tcell's terminfo lookup, not a missing file:
# /usr/share/terminfo/74/tmux-256color exists and ncurses finds it (`infocmp
# tmux-256color` works), and COLORTERM=truecolor is already set in the pane —
# neither is enough. xterm-256color is an entry tcell handles, and with COLORTERM
# present it then goes to 24-bit and the skin renders exactly.
#
# Scoped on purpose. Only k9s is affected, because only k9s uses tcell — nvim,
# bat, tig and fzf are all correct in tmux already. In particular do NOT "fix"
# this by changing default-terminal in tmux/rc.d/00-options.conf: that would
# change TERM for every program to fix one, and tmux wants a tmux-*/screen-*
# entry inside, which together with `terminal-features ',*:RGB'` is what gives
# everything else its truecolor.
k9s() {
  if [[ -n $TMUX ]]; then
    TERM=xterm-256color command k9s "$@"
  else
    command k9s "$@"
  fi
}

# Palace notes: thin `plc` wrappers; the vault is in ~/.plc/.plcrc.
source "${ISGRC:-$HOME/.rc}/zsh/palace.zsh"

# Machine-local, gitignored aliases/functions (work-specific helpers, private
# repo names, employer paths). Never published; source it only if it exists.
[ -f "${ISGRC:-$HOME/.rc}/zsh/aliases.ignored.zsh" ] \
   && source "${ISGRC:-$HOME/.rc}/zsh/aliases.ignored.zsh"
