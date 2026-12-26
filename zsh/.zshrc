# escape hatch — `ZSH_BARE=1 zsh` skips this entire config: no theme, banner,
# plugins or highlighting; a bare shell for testing
[[ -n $ZSH_BARE ]] && return

# startup timing — read by banner_render (banner.zsh). A new shell counts from
# its own start ($SECONDS), so .zshenv and .zprofile are in; a re-source counts
# from here.
zmodload zsh/datetime
if (( ${+_BANNER_T0} )); then
    typeset -gF _BANNER_T0=$EPOCHREALTIME
else
    typeset -F SECONDS
    typeset -gF _BANNER_T0=$(( EPOCHREALTIME - SECONDS ))
    typeset -i SECONDS
fi

# Repo root, resolved from THIS file's real path so the config works under any
# directory name (~/.rc, ~/.dotfiles, …) — not just a hardcoded one. %x = the
# file being sourced; :A resolves the ~/.zshrc symlink to the repo; :h:h climbs
# zsh/ up to the repo root. Exported so children (tmux, scripts) can use it too.
export ISGRC="${${(%):-%x}:A:h:h}"

# Everything else lives in rc.d/, one concern per file, sourced in the order
# of the two-digit prefix from ~/.config/rc/zsh, where .rcboot links the enabled
# ones. A checkout never bootstrapped loads all of rc.d/.
_rc_d=~/.config/rc/zsh
[[ -d $_rc_d ]] || _rc_d=$ISGRC/zsh/rc.d
# (n) sorts numerically, <-> matches any number, N allows an empty directory,
# -. skips links left dangling by a fragment since removed from the repo.
for _rc_frag in $_rc_d/<->-*.zsh(Nn-.); do
    source $_rc_frag
done
unset _rc_d _rc_frag

# The startup banner, part of the shell rather than a fragment to enable.
source $ISGRC/zsh/banner.zsh

# This box's own settings (zsh/zshrc.local.example), after every fragment and
# the banner's defaults, so they win. Then the banner, which reports them.
[[ -r ~/.zshrc.local ]] && source ~/.zshrc.local

# Claude Code runs its commands in a snapshot of this file, sourced by a
# non-interactive shell: keep PATH and exports, drop what breaks scripts.
if [[ ! -o interactive ]]; then
    unalias -a
    unfunction dd pr 2>/dev/null
    setopt no_nomatch
    return 0
fi

banner_render
