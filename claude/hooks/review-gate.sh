#!/usr/bin/env bash
# No unreviewed push from Claude.
#   check    git's pre-push hook (git/.gitconfig), only under Claude Code:
#            refuses commits that no refuter has passed.
#   guard    PreToolUse on Bash: refuses --no-verify, which skips check.
#   record   SubagentStop of the refuter: saves the commits it passed.
set -euo pipefail

state="$HOME/.claude/review-gate"
max_lines=20
# Both match lowercased paths; auth but not author, and the hooks of agents
# and git but not React's.
docs='\.(md|mdx|rst)$|(^|/)docs/.*\.txt$|(^|/)(readme|log)(\.txt)?$'
sensitive='auth([^o]|o[^r]|ori|$)|(^|/)\.?(claude|codex|git)/hooks/'
sensitive+='|(^|/)(\.?githooks|\.husky|migrations|\.github/workflows)/'
# Every landing bumps VERSION; that alone must not void a review.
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
# <commit the remote ref holds> has, and that no review covers. A patch-id
# survives a clean rebase; --verbatim, because whitespace is code in Python.
unreviewed() {
    local known='' id sha
    if [[ ! "$2" =~ ^0+$ ]] && git cat-file -e "$2" 2>/dev/null; then
        known="$2"
    fi
    git rev-list --reverse --no-merges "$1" --not --remotes $known |
    diffs -p | git patch-id --verbatim |
    while read -r id sha; do
        [ -e "$state/passed/$id" ] || echo "$id $sha"
    done
}

pass() {
    local id
    mkdir -p "$state/passed"
    while read -r id _; do : > "$state/passed/$id"; done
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
    local tip old new list='' tips='' shas id
    while read -r _ tip _ old; do
        [[ ! "$tip" =~ ^0+$ ]] || continue
        new="$(unreviewed "$tip" "$old")"
        [ -n "$new" ] || continue
        list+="$new"$'\n'
        tips+="Tip: $(git rev-parse "$tip^{commit}")"$'\n'
    done
    list="$(awk 'NF && !seen[$1]++' <<<"$list")"
    [ -n "$list" ] || return 0
    if [ "${REVIEW:-}" = skip ]; then
        pass <<<"$list"
        return 0
    fi
    shas="$(cut -d ' ' -f 2 <<<"$list")"
    ! trivial <<<"$shas" || return 0
    id="$(cut -d ' ' -f 1 <<<"$list" | sort | git hash-object --stdin)"
    mkdir -p "$state/pending"
    find "$state/pending" -type f -mtime +30 -delete
    echo "$list" > "$state/pending/$id.ids"
    {
        printf 'ID: %s\nRepo: %s\n%s\n' "$id" "$PWD" "$tips"
        diffs --pretty=medium -p <<<"$shas"
    } > "$state/pending/$id.diff"
    say "$(wc -l <<<"$list" | tr -d ' ') commit(s) have no review yet, so" \
        "the push is refused." \
        "1. Launch the isg-skills:refuter agent with the Agent tool, so the" \
        "   user can watch it; never through the shell (claude -p). If you" \
        "   don't have that agent, stop and ask the user to run" \
        "   /reload-plugins or reopen the session with claude --resume." \
        "   Give it the goal of the change and this diff, not your reasoning:" \
        "   $state/pending/$id.diff" \
        "2. On a pass, push again. Otherwise fix the blocking findings, keep" \
        "   each failing command as a test, commit and push: that starts a" \
        "   new round with a fresh refuter." \
        "3. After two failed rounds, stop and ask the user." \
        "Prefix the push with REVIEW=skip only when the user has said to" \
        "skip the review."
    return 1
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

record() {
    local last id
    last="$(jq -r '.last_assistant_message // ""' | awk 'NF { l = $0 }
        END { gsub(/^[ \t*`]+|[ \t*`]+$/, "", l); print l }')"
    [[ "$last" =~ ^VERDICT:\ pass\ ([0-9a-f]{40,64})$ ]] || return 0
    id="$state/pending/${BASH_REMATCH[1]}"
    [ -f "$id.ids" ] || return 0
    pass < "$id.ids"
    rm -f "$id.ids" "$id.diff"
}

case "${1:-}" in
    check | guard | record) "$1" ;;
    *) echo "usage: review-gate.sh check|guard|record" >&2; exit 1 ;;
esac
