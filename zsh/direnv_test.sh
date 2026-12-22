#!/usr/bin/env bash
# Enters and leaves a directory whose .envrc activates a venv, with
# rc.d/22-direnv.zsh loaded, and checks VIRTUAL_ENV and the prompt's venv.
set -euo pipefail

command -v direnv > /dev/null || { echo "skip: no direnv"; exit 0; }
repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT

unset VIRTUAL_ENV ${!DIRENV_@} ${!XDG_@}
export HOME="$tmp" ZDOTDIR="$tmp"
mkdir -p "$tmp/proj/.venv/bin"
cat > "$tmp/proj/.envrc" <<'EOF'
export VIRTUAL_ENV="$PWD/.venv"
PATH_add .venv/bin
EOF
direnv allow "$tmp/proj" 2> /dev/null

cat > "$tmp/.zshrc" <<EOF
source "$repo/zsh/rc.d/08-cache.zsh"
source "$repo/zsh/rc.d/22-direnv.zsh"
source "$repo/zsh/isg.zsh-theme"
EOF

fails=0
check() {
    local what="$1" want="$2" got="$3"
    if [ "$got" = "$want" ]; then
        echo "ok   $what"
    else
        echo "FAIL $what: want '$want', got '$got'"
        fails=$((fails + 1))
    fi
}

zsh -ic '
    show() { print -r -- "[$VIRTUAL_ENV][$(__isg::current_venv)]" }
    cd ~/proj; show
    cd ~; show
    VIRTUAL_ENV=~/proj/.venv; show
' > "$tmp/out" 2> /dev/null
out() { sed -n "$1p" "$tmp/out"; }

check "cd in loads the venv" "[$tmp/proj/.venv][(.venv) ]" "$(out 1)"
check "cd out unloads it" "[][]" "$(out 2)"
check "a venv off PATH is not shown" "[$tmp/proj/.venv][]" "$(out 3)"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
