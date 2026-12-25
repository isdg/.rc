# --- vi mode on the command line ---
bindkey -v
# KEYTIMEOUT is in 1/100s. =10 → 100ms: snappy ESC (default 40=400ms feels
# laggy) while still giving multi-byte escape sequences time to assemble. At
# =1 (10ms) the trailing bytes of the bracketed-paste markers \e[200~/\e[201~
# and arrow keys race the timeout across Ghostty→tmux→zsh; a lost race makes
# ZLE read the lone ESC as "enter vicmd", so part of a paste is interpreted as
# vi normal-mode commands and a character gets eaten (intermittent dropped
# letter on paste).
export KEYTIMEOUT=10

# Backspace deletes anything on the line, not just what this insert session typed.
# zsh binds viins ^? to vi-backward-delete-char, which "won't delete past the point
# where insert mode was last entered" — and a lost paste race plants that mid-paste.
bindkey -M viins '^?' backward-delete-char
bindkey -M viins '^H' backward-delete-char

# Emacs line editing, as in readline and the nvim command line. Stock viins
# self-inserts most of these, and its vi-* kills stop where insert began.
bindkey -M viins '^A' beginning-of-line
bindkey -M viins '^E' end-of-line
bindkey -M viins '^B' backward-char
bindkey -M viins '^F' forward-char
bindkey -M viins '^D' delete-char-or-list
bindkey -M viins '^K' kill-line
bindkey -M viins '^U' backward-kill-line
bindkey -M viins '^W' backward-kill-word
bindkey -M viins '^Y' yank
bindkey -M viins '^_' undo
bindkey -M viins '^S' history-incremental-search-forward
# Meta arrives as Esc+key inside KEYTIMEOUT: these cost only an Esc followed
# by the same key within 100ms, which would otherwise be a vicmd command.
bindkey -M viins '^[b' backward-word
bindkey -M viins '^[f' forward-word
bindkey -M viins '^[d' kill-word
bindkey -M viins '^[^?' backward-kill-word
bindkey -M viins '^[.' insert-last-word

# zsh's own beginning-of-buffer-or-history leaves for history from anywhere on
# the first line, so on a one-line command it never goes to the start.
beginning-of-text-or-history() {
    if (( CURSOR )); then
        CURSOR=0
    else
        zle beginning-of-history
    fi
}
end-of-text-or-history() {
    if (( CURSOR < $#BUFFER )); then
        CURSOR=$#BUFFER
    else
        zle end-of-history
    fi
}
zle -N beginning-of-text-or-history
zle -N end-of-text-or-history
bindkey -M viins '^[<' beginning-of-text-or-history
bindkey -M viins '^[>' end-of-text-or-history

# To the blank line before or after the paragraph, as in emacs; zsh has no
# widget for it.
backward-paragraph() {
    local text="$LBUFFER${RBUFFER%%$'\n'*}"
    local -a above=("${(@f)text}")
    while (( $#above )) && [[ $above[-1] != *[^[:space:]]* ]]; do
        above[-1]=()
    done
    while (( $#above )) && [[ $above[-1] == *[^[:space:]]* ]]; do
        above[-1]=()
    done
    (( $#above )) && above[-1]=''
    text="${(F)above}"
    CURSOR=$#text
}
forward-paragraph() {
    local text="${LBUFFER##*$'\n'}$RBUFFER"
    local -a below=("${(@f)text}")
    while (( $#below )) && [[ $below[1] != *[^[:space:]]* ]]; do
        below[1]=()
    done
    while (( $#below )) && [[ $below[1] == *[^[:space:]]* ]]; do
        below[1]=()
    done
    text="${(F)below}"
    CURSOR=$(( $#BUFFER - $#text ))
}
zle -N backward-paragraph
zle -N forward-paragraph
bindkey -M viins '^[{' backward-paragraph
bindkey -M viins '^[}' forward-paragraph

# jJ leaves insert mode. A plain 'jJ' bindkey holds j back for KEYTIMEOUT
# (100ms, too short), so j is typed at once and J within 1s takes it back.
zmodload zsh/datetime
typeset -gF _vi_j_at
typeset -gi _vi_j_cursor=-1
typeset -g _vi_j_key
# Keyed on $KEYS so 24-russian.zsh can bind оО to the same pair. $KEYS is
# inserted by hand: self-insert keeps only the last byte of a key like о.
function vi-insert-j() {
   [[ $ZLE_STATE == *overwrite* ]] && RBUFFER=${RBUFFER:1}
   LBUFFER+=$KEYS
   _vi_j_at=$EPOCHREALTIME _vi_j_cursor=$CURSOR _vi_j_key=$KEYS
}
function vi-escape-jJ() {
   if (( CURSOR == _vi_j_cursor && EPOCHREALTIME - _vi_j_at < 1 )) \
      && [[ $KEYS == ${(U)_vi_j_key} && $LBUFFER == *$_vi_j_key ]]; then
      LBUFFER=${LBUFFER%$_vi_j_key}
      _vi_j_cursor=-1
      zle vi-cmd-mode
   else
      [[ $ZLE_STATE == *overwrite* ]] && RBUFFER=${RBUFFER:1}
      LBUFFER+=$KEYS
   fi
}
zle -N vi-insert-j
zle -N vi-escape-jJ
bindkey -M viins 'j' vi-insert-j
bindkey -M viins 'J' vi-escape-jJ

# In normal mode: v or n opens $EDITOR on the current command line
autoload -Uz edit-command-line
zle -N edit-command-line
bindkey -M vicmd 'n' edit-command-line

function _clip_copy() {
   printf "%s" "$1" | pbcopy 2>/dev/null \
      || printf "%s" "$1" | xclip -selection clipboard 2>/dev/null
}

# Plain y is zsh's own yank, as in nvim; the clipboard is <Space>y in visual mode
# (the `visual` keymap, nvim's x mode), so it never collides with <Space>y*.
function vi-yank-clipboard() {
   zle vi-yank
   _clip_copy "$CUTBUFFER"
}
zle -N vi-yank-clipboard
bindkey -M visual ' y' vi-yank-clipboard

# In normal mode: <Space>p / <Space>P put the system clipboard after / before
# the cursor, like vim's "+p / "+P. CUTBUFFER is restored so plain p still puts
# the last yank.
function vi-put-clipboard() {
   local saved="$CUTBUFFER"
   CUTBUFFER="$(pbpaste 2>/dev/null || xclip -selection clipboard -o 2>/dev/null)"
   if [[ $WIDGET == *-before ]]; then
      zle vi-put-before
   else
      zle vi-put-after
   fi
   CUTBUFFER="$saved"
}
zle -N vi-put-clipboard
zle -N vi-put-clipboard-before vi-put-clipboard
bindkey -M vicmd ' p' vi-put-clipboard
bindkey -M vicmd ' P' vi-put-clipboard-before
# Lone Space (vi-forward-char, same as l) unbound so Space acts as a pure leader:
# ZLE waits for the next key untimed instead of cutting off at KEYTIMEOUT.
bindkey -M vicmd -r ' '

# The rest of the <Space> leader, on nvim's letters. No leader key is both bound
# and a prefix (hence yy, not y), so every one of them waits untimed.
function vi-yank-line-clipboard() { _clip_copy "$BUFFER"; zle -M "copied command line" }
function vi-yank-cwd-clipboard() { _clip_copy "$PWD"; zle -M "copied $PWD" }
function vi-yank-cwd-name-clipboard() { _clip_copy "${PWD:t}"; zle -M "copied ${PWD:t}" }
# Relative to the repo root; outside a repo, ~-relative.
function vi-yank-cwd-rel-clipboard() {
   local rel
   if rel=$(git rev-parse --show-prefix 2>/dev/null); then
      rel=${${rel%/}:-.}
   else
      rel=${(D)PWD}
   fi
   _clip_copy "$rel"
   zle -M "copied $rel"
}
zle -N vi-yank-line-clipboard
zle -N vi-yank-cwd-clipboard
zle -N vi-yank-cwd-name-clipboard
zle -N vi-yank-cwd-rel-clipboard

bindkey -M vicmd ' yy' vi-yank-line-clipboard
bindkey -M vicmd ' yf' vi-yank-cwd-name-clipboard
bindkey -M vicmd ' yp' vi-yank-cwd-clipboard
bindkey -M vicmd ' yP' vi-yank-cwd-rel-clipboard
bindkey -M vicmd ' x'  kill-whole-line
bindkey -M vicmd ' a'  fzf-rg-live-widget
bindkey -M vicmd ' A'  fzf-rg-filter-widget
bindkey -M vicmd ' gd' fzf-git-changed-widget
bindkey -M vicmd ' gm' fzf-git-commit-widget
bindkey -M vicmd ' b'  fzf-git-branch-widget
bindkey -M vicmd ' J'  fzf-dirstack-widget
# fzf's own widgets, from its key-bindings.zsh (loaded before this file).
(( $+widgets[fzf-file-widget] ))    && bindkey -M vicmd ' f' fzf-file-after-widget
(( $+widgets[fzf-cd-widget] ))      && bindkey -M vicmd ' j' fzf-cd-widget
(( $+widgets[fzf-history-widget] )) && bindkey -M vicmd ' ;' fzf-history-widget
(( $+widgets[fzf-history-widget] )) && bindkey -M vicmd ' r' fzf-history-widget

# K: help for the command under the cursor, as in vim. zsh's run-help knows
# builtins and `git commit`; its stock alias to man does not.
(( $+aliases[run-help] )) && unalias run-help
autoload -Uz run-help run-help-git run-help-ip run-help-openssl run-help-sudo
bindkey -M vicmd K run-help
# The widget runs `run-help cmd` as a command line: keep it out of history.
function _run_help_unlogged() { [[ $1 != run-help\ * ]] }
autoload -Uz add-zsh-hook
add-zsh-hook zshaddhistory _run_help_unlogged

# Cursor shape per mode; VI_MODE picks the isg prompt caret (isg.zsh-theme).
VI_MODE=ins
# Before the prompt is drawn: zle-line-init runs after, and would flash.
_vi_mode_reset() { VI_MODE=ins }
add-zsh-hook precmd _vi_mode_reset

function zle-keymap-select {
   case $KEYMAP in
      vicmd)      VI_MODE=cmd; print -n '\e[2 q'
                  (( $+functions[_ru_mirror] )) && _ru_mirror ;;
      main|viins) VI_MODE=ins; print -n '\e[6 q' ;;
   esac
   # Undrawn, a second reset would climb a line and erase the output above.
   zle reset-prompt; zle -R
}
function zle-line-init {
   # Ctrl+C in another precmd hook, a slow direnv's, skips _vi_mode_reset.
   [[ $VI_MODE == ins ]] || { VI_MODE=ins; zle reset-prompt }
   print -n '\e[6 q'
}
function zle-line-finish { print -n '\e[2 q' }
zle -N zle-keymap-select
zle -N zle-line-init
zle -N zle-line-finish
