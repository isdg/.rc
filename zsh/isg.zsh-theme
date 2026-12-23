#
# isg ZSH Theme
#
# Forked from Sobole ZSH Theme by Nikita Sobolev (github.com/sobolevn)
# Original: https://github.com/sobolevn/sobole-zsh-theme
# License: WTFPL

# Testing colors:
#
# for i in {0..255} ; do
#   printf "\x1b[48;5;%sm%3d\e[0m " "$i" "$i"
#   if (( i == 15 )) || (( i > 15 )) && (( (i-15) % 6 == 0 )); then
#     printf "\n";
#   fi
# done

# ----------------------------------------------------------------------------
# PROMPT settings
# These settings changes how your terminal prompt looks like
# ----------------------------------------------------------------------------

# The caret alone. __isg::precmd prints the top line when it changes.
PROMPT='$(__isg::current_caret) '

PROMPT2='. '

# No RPROMPT: the exit-status segment that lived here shouted `130 ⚠️` on every
# fzf Esc and Ctrl-C as loudly as on a real failure. `echo $?` on demand instead.

__isg::context () {
  # Printed as it is, never as a prompt: prompt_subst would run a $(...) in
  # the name of a branch or a directory.
  local line="$(__isg::current_venv)$(__isg::user_info)$(__isg::current_dir)"
  line+=" $(git_prompt_info)"
  REPLY=${(%)line}
}

__isg::print_context () {
  # $1, a context, with the date right-aligned, one column spare.
  setopt localoptions extendedglob
  local right=${(%):-'%D{%Y-%m-%d %H:%M:%S %z}'}
  local plain=${1//$'\e'\[[0-9;]#m/}
  local -i pad=$(( COLUMNS - ${(m)#plain} - ${(m)#right} - 1 ))
  # The tmux status bar's grey: ISG_UI_FG in theme/palette.sh.
  local grey='#555555'
  [[ "$ISG_THEME_MODE" == 'dark' ]] && grey='#c0c0c0'
  if (( pad > 0 )); then
    print -r -- "$1${(l:pad:)}${(%):-%F{$grey\}$right%f}"
  else
    print -r -- "$1"
  fi
}

__isg::is_root () { [[ "$USER" == 'root' ]] || (( EUID == 0 )) }

__isg::current_caret () {
  # user:  % in normal, > in insert    root:  @ in normal, # in insert
  # VI_MODE is kept by 17-vimode; without it the caret stays on normal.
  local color sign
  if __isg::is_root; then
    color='red'
    if [[ $VI_MODE == ins ]]; then sign='#'; else sign='@'; fi
  else
    if [[ "$ISG_THEME_MODE" == 'dark' ]]; then
      color='white'
    else
      color='black'
    fi
    if [[ $VI_MODE == ins ]]; then sign='>'; else sign='%%'; fi
  fi
  echo "%{$fg[$color]%}$sign%{$reset_color%}"
}

__isg::current_dir () {
  # Settings up current directory and settings max width for it:
  local max_pwd_length="${ISG_MAX_DIR_LEN:-65}"
  local color

  color='blue'

  if (( ${#PWD} > max_pwd_length )); then
    echo "%{$fg_bold[$color]%}%-1~ ... %2~%{$reset_color%} "
  else
    echo "%{$fg_bold[$color]%}%~%{$reset_color%} "
  fi
}

__isg::user_info () {
  # Nothing in your own local shell. The tty stays the login user's under su
  # and sudo, so one that isn't yours means you switched user.
  if [[ -n "$SSH_TTY" ]] || [[ -n "$SSH_CONNECTION" ]]; then
    echo "%n@%m "
  elif __isg::is_root || [[ -n "$TTY" && ! -O "$TTY" ]]; then
    echo "@%n "
  fi
}

# ----------------------------------------------------------------------------
# virtualenv settings
# These settings changes how virtualenv is displayed.
# ----------------------------------------------------------------------------

# Disable the standard prompt:
export VIRTUAL_ENV_DISABLE_PROMPT=1

__isg::current_venv () {
  # An inherited VIRTUAL_ENV (the `vscode` terminal) is not an active venv;
  # one on PATH is, whether `activate` or direnv put it there.
  if [[ -n "$VIRTUAL_ENV" && ":$PATH:" == *":$VIRTUAL_ENV/bin:"* ]]; then
    local dir=$(basename "$VIRTUAL_ENV")
    echo "($dir) "
  fi
}

# ----------------------------------------------------------------------------
# VCS specific colors and icons
# These settings defines how icons and text is displayed for
# vcs-related stuff. We support only `git`.
# ----------------------------------------------------------------------------

ZSH_THEME_GIT_PROMPT_PREFIX="%{$fg[green]%}"
ZSH_THEME_GIT_PROMPT_SUFFIX="%{$reset_color%}"
# ASCII, not ✗/✔: * for a dirty tree is git's own convention (__git_ps1 marks
# unstaged work with it), and both glyphs survive a terminal or font that has
# no opinion about U+2714.
ZSH_THEME_GIT_PROMPT_DIRTY=" %{$fg[red]%}*%{$reset_color%}"
ZSH_THEME_GIT_PROMPT_CLEAN=" %{$fg[green]%}=%{$reset_color%}"
# Ahead of / behind the upstream. Yellow for work you have not pushed, since it
# is the one that is yours to act on; blue for commits waiting to come down.
ZSH_THEME_GIT_PROMPT_AHEAD="%{$fg[yellow]%}"
ZSH_THEME_GIT_PROMPT_BEHIND="%{$fg[blue]%}"
ZSH_THEME_GIT_PROMPT_UNMERGED="%{$fg[cyan]%}§%{$reset_color%}"
ZSH_THEME_GIT_PROMPT_ADDED="%{$fg[green]%}✚%{$reset_color%}"

# ----------------------------------------------------------------------------
# `ls` colors
# Made with: http://geoff.greer.fm/lscolors/
# ----------------------------------------------------------------------------

export LSCOLORS='exfxcxdxBxegedabagacab'
export LS_COLORS='di=34:ln=35:so=32:pi=33:ex=1;31:bd=34;46:cd=34;43:su=30;41:sg=30;46:tw=30;42:ow=30;41'

# Turns on colors with default unix `ls` command:
export CLICOLOR=1

# ----------------------------------------------------------------------------
# `grep` colors and options
# ----------------------------------------------------------------------------

export GREP_COLORS='mt=1;35'

# ----------------------------------------------------------------------------
# `zstyle` colors
# Internal zsh styles: completions, suggestions, etc
# ----------------------------------------------------------------------------

zstyle ':completion:*' list-colors ${(s.:.)LS_COLORS}
# set descriptions format to enable group support
zstyle ':completion:*:descriptions' format '[%d]'

# ----------------------------------------------------------------------------
# zsh-syntax-highlighting, fzf, and bat tweaks
# This setting works only if `$ISG_SYNTAX_HIGHLIGHTING` is not false.
# Each tool is only modified if installed.
# ----------------------------------------------------------------------------

if [[ "$ISG_SYNTAX_HIGHLIGHTING" != 'false' ]]; then
  typeset -A ZSH_HIGHLIGHT_STYLES

  # Disable strings highlighting:
  ZSH_HIGHLIGHT_STYLES[single-quoted-argument]='none'
  ZSH_HIGHLIGHT_STYLES[double-quoted-argument]='none'

  if [[ "$ISG_THEME_MODE" == 'dark' ]]; then
    ZSH_HIGHLIGHT_STYLES[path]='fg=white,underline'
  fi

  # Custom bat/syntect themes that mirror the vim colorschemes exactly, so
  # fzf/bat previews match the editor (see bat/themes/vs_*.tmTheme). Override
  # per-mode with ISG_SYNTAX_THEME_DARK / ISG_SYNTAX_THEME_LIGHT.
  if [[ "$ISG_THEME_MODE" == 'dark' ]]; then
    export ISG_SYNTAX_THEME="${ISG_SYNTAX_THEME_DARK:-vs_dark}"
  else
    export ISG_SYNTAX_THEME="${ISG_SYNTAX_THEME_LIGHT:-vs_light}"
  fi

  # If `bat` is installed, then change the theme for it:
  # https://github.com/sharkdp/bat
  if (( $+commands[bat] )); then
    export BAT_THEME="$ISG_SYNTAX_THEME"
  fi
fi

# ----------------------------------------------------------------------------
# less (and man) colors
# ----------------------------------------------------------------------------

if [[ "$ISG_LESS_THEME" != 'false' ]]; then
  if [[ "$ISG_THEME_MODE" == 'dark' ]]; then
    export LESS_TERMCAP_mb=$'\e[1;35m'
    export LESS_TERMCAP_md=$'\e[1;35m'
  else
    export LESS_TERMCAP_mb=$'\e[1;34m'
    export LESS_TERMCAP_md=$'\e[1;34m'
  fi
  export LESS_TERMCAP_me=$'\e[0m'
  export LESS_TERMCAP_se=$'\e[0m'
  export LESS_TERMCAP_so=$'\e[30m'
  export LESS_TERMCAP_ue=$'\e[0m'
  export LESS_TERMCAP_us=$'\e[1;32m'
  # Search matches only (the prompt keeps `so`): white on 256-colour red, which
  # stays vivid in both modes where ANSI 1 goes pink in dark.
  export LESS='--use-color -DS231.160'
fi

# ----------------------------------------------------------------------------
# zsh hooks
# ----------------------------------------------------------------------------

_ISG_ADD_LINE_SEPARATOR='false'
_ISG_CONTEXT=

__isg::preexec () {
  if [[ $# -eq 0 ]] || [[ "$2" == 'clear' ]]; then
    _ISG_ADD_LINE_SEPARATOR='false'
    _ISG_CONTEXT=
  else
    _ISG_ADD_LINE_SEPARATOR='true'
  fi
}

__isg::precmd () {
  local cmd_result="$?" REPLY
  if [[ "$_ISG_ADD_LINE_SEPARATOR" == 'true' ]] ||
     [[ "$cmd_result" -ne 0 ]]; then
    print
  fi
  __isg::context
  if [[ "$PWD $REPLY" != "$_ISG_CONTEXT" ]]; then
    _ISG_CONTEXT="$PWD $REPLY"
    __isg::print_context "$REPLY"
  fi
}

# Ctrl+L keeps the top line, which a bare clear would take with it.
__isg::clear_screen () {
  local REPLY
  __isg::context
  zle -I
  print -n '\e[H\e[2J'
  __isg::print_context "$REPLY"
}
zle -N clear-screen __isg::clear_screen

autoload -Uz add-zsh-hook
add-zsh-hook preexec __isg::preexec
add-zsh-hook precmd __isg::precmd
