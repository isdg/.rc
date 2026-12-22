#!/usr/bin/env bash
# Exercises cxw against a throwaway repo and $HOME, with a fake codex that
# logs its arguments and the worktree locks it sees.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp="$(cd "$(mktemp -d)" && pwd -P)"
fails=0

check() {
    local what="$1"; shift
    if "$@"; then
        echo "ok   $what"
    else
        echo "FAIL $what"
        fails=$((fails + 1))
    fi
}

export HOME="$tmp/home" CODEX_HOME="$tmp/codex"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
git config --global user.name test
git config --global user.email test@example.com
mkdir -p "$HOME" "$CODEX_HOME/hooks" "$tmp/bin"
ln -s "$root/codex/hooks/worktree.sh" "$CODEX_HOME/hooks/worktree.sh"
cat > "$tmp/bin/codex" <<'EOF'
#!/bin/sh
printf '%s\n' "$@" > "$CODEX_LOG"
git -C "$2" worktree list --porcelain | grep '^locked' >> "$CODEX_LOG"
exit 7
EOF
chmod +x "$tmp/bin/codex"
export PATH="$tmp/bin:$PATH"

main="$HOME/proj-main"
git init -q "$main"
git -C "$main" commit -q --allow-empty -m init

# cxw_in <dir> <log> [args]
cxw_in() (
    cd "$1"
    export CODEX_LOG="$2"
    shift 2
    ISGRC="$root" zsh -f -c '
        source "$ISGRC/zsh/rc.d/15-aliases.zsh"
        cxw "$@"
    ' _ "$@"
)
named() { [[ "$1" =~ ^"$HOME"/proj-[a-z]+-[0-9a-f]{4}$ ]]; }
locks() { git -C "$main" worktree list --porcelain | grep -c '^locked'; }

rc=0
cxw_in "$main" "$tmp/log" exec 'two words' || rc=$?
dir="$(sed -n 2p "$tmp/log")"
check "codex starts in ~/<repo>-<word>-<4 hex>" named "$dir"
check "its arguments pass through whole" \
    test "$(sed -n '1p;3,4p' "$tmp/log")" = $'-C\nexec\ntwo words'
check "the worktree is locked while codex runs" \
    grep -qx 'locked codex is running' "$tmp/log"
check "and unlocked once it exits" test "$(locks)" = 0
check "codex's exit status is kept" test "$rc" -eq 7
check "the worktree outlives the session" test -d "$dir"

rc=0
cxw_in "$tmp" "$tmp/log-outside" 2>/dev/null || rc=$?
check "outside git it fails" test "$rc" -ne 0
check "without starting codex" test ! -e "$tmp/log-outside"

[ "$fails" -eq 0 ] || { echo "$fails failed"; exit 1; }
