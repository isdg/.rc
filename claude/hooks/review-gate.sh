#!/usr/bin/env bash
# Every push from Claude gets a review, after it; no push waits for one.
#   check    git's pre-push hook (git/.gitconfig), only under Claude Code:
#            saves the diff of the commits it hasn't seen before.
#   guard    PreToolUse on Bash: refuses --no-verify, which skips check.
#   remind   PostToolUse on Bash: asks Claude to have those diffs reviewed.
set -euo pipefail

state="$HOME/.claude/review-gate"
max_lines=20
# Both match lowercased paths; auth but not author, and the hooks of agents
# and git but not React's.
docs='\.(md|mdx|rst)$|(^|/)docs/.*\.txt$|(^|/)(readme|log)(\.txt)?$'
sensitive='auth([^o]|o[^r]|ori|$)|(^|/)\.?(claude|codex|git)/hooks/'
sensitive+='|(^|/)(\.?githooks|\.husky|migrations|\.github/workflows)/'
# Every landing bumps VERSION; that alone must not ask for a new review.
paths=(':(top)' ':(top,exclude)VERSION')
umask 077

say() { printf 'review-gate: %s\n' "$@" >&2; }

# Commits on stdin, diffs out. Plumbing, because log.* and diff.* settings
# change what `git log` prints, and with it every patch-id.
diffs() {
    git diff-tree --stdin --root -r --no-ext-diff --no-textconv "$@" \
        -- "${paths[@]}"
}

# "<patch-id> <commit>" for each commit of <tip> that neither a remote nor
# <commit the remote ref holds> has, and that check hasn't seen. A patch-id
# survives a clean rebase; --verbatim, because whitespace is code in Python.
unseen() {
    local known='' id sha
    if [[ ! "$2" =~ ^0+$ ]] && git cat-file -e "$2" 2>/dev/null; then
        known="$2"
    fi
    git rev-list --reverse --no-merges "$1" --not --remotes $known |
    diffs -p | git patch-id --verbatim |
    while read -r id sha; do
        [ -e "$state/seen/$id" ] || echo "$id $sha"
    done
}

# trivial: whether the commits on stdin are docs only, or few lines, with no
# sensitive path. -z, because git quotes odd names otherwise.
trivial() {
    diffs --no-commit-id --numstat -z | tr '\0' '\n' |
    DOCS="$docs" SENSITIVE="$sensitive" awk -F '\t' -v max="$max_lines" '
        NF < 3 { next }
        { path = tolower($0); sub(/^[^\t]*\t[^\t]*\t/, "", path) }
        { lines += $1 + $2 }
        path ~ ENVIRON["SENSITIVE"] { risky = 1 }
        path !~ ENVIRON["DOCS"] { code = 1 }
        END { exit risky || (code && lines > max) }'
}

# Git gives one "<local ref> <commit> <remote ref> <commit>" line per ref;
# zeros stand for no commit: a deletion, or a new remote ref.
check() {
    local tip old new list='' tips='' shas repo diff id
    while read -r _ tip _ old; do
        [[ ! "$tip" =~ ^0+$ ]] || continue
        new="$(unseen "$tip" "$old")"
        [ -n "$new" ] || continue
        list+="$new"$'\n'
        tips+="Tip: $(git rev-parse "$tip^{commit}")"$'\n'
    done
    list="$(awk 'NF && !seen[$1]++' <<<"$list")"
    [ -n "$list" ] || return 0
    mkdir -p "$state"/{seen,diffs,new}
    find "$state" -type f -mtime +30 -delete
    if [ "${REVIEW:-}" != skip ]; then
        shas="$(cut -d ' ' -f 2 <<<"$list")"
        ! trivial <<<"$shas" || return 0
        # The main checkout: a worktree may be gone before its review ends.
        repo="$(git worktree list --porcelain | sed -n '1s/^worktree //p')"
        diff="$state/diffs/$(git hash-object --stdin <<<"$list").diff"
        {
            printf 'Repo: %s\n%s\n' "$repo" "$tips"
            diffs --pretty=medium -p <<<"$shas"
        } > "$diff"
        echo "$diff" >> "$state/new/$CLAUDE_CODE_SESSION_ID"
    fi
    while read -r id _; do : > "$state/seen/$id"; done <<<"$list"
}

# Matches the bare words: parsing shell to tell a real push from a mention
# leaves gaps, and a false refusal only costs a second call.
guard() {
    jq -e '.tool_input.command // "" |
        contains("push") and contains("--no-verify")' >/dev/null || return 0
    say "a push with --no-verify would skip the review gate. Push without" \
        "it, or with REVIEW=skip if the user said to skip the review. If" \
        "--no-verify is for another command, run that in a call of its own."
    exit 2
}

# A hook of its own, because Claude often filters what a push prints.
remind() {
    local note mine
    note="$state/new/$(jq -r .session_id)"
    mine="$note.$$"
    mv "$note" "$mine" 2>/dev/null || return 0
    jq -Rs '{hookSpecificOutput: {
        hookEventName: "PostToolUse", additionalContext: (
"A push had commits that no review has seen. Nothing waits for one: go on
with the work, the PR included. The diffs:

\(.)
Start the isg-skills:refuter agent on each, in the background, with the
Agent tool. Give it the goal of the change and the path of the diff, not
your reasoning. If you cannot start it, tell the user there was no review.

Fix each blocking finding in a commit of its own, with the failing command
as a test, and push. The review of those fixes is the last one: push later
fixes with REVIEW=skip, which is otherwise only for when the user said to
skip the review.

Whenever you tell the user that the work or its PR is ready, say where the
review stands: running, clean, or what is still open.")}}' "$mine"
    rm "$mine"
}

case "${1:-}" in
    check | guard | remind) "$1" ;;
    *) echo "usage: review-gate.sh check|guard|remind" >&2; exit 1 ;;
esac
