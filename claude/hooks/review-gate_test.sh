#!/usr/bin/env bash
# Pushes for real, from a throwaway clone to a throwaway origin, with the
# pre-push hook that git/.gitconfig configures.
set -euo pipefail

here="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
hook="$here/review-gate.sh"
tmp="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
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

export HOME="$tmp/home"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
unset CLAUDECODE REVIEW
git config --global user.name test
git config --global user.email test@example.com
git config --global init.defaultBranch main
git config --global push.default current
for key in event command; do
    git config --global "hook.review-gate.$key" "$(git config \
        --file "$here/../../git/.gitconfig" "hook.review-gate.$key")"
done
mkdir -p "$HOME/.claude/hooks"
ln -s "$hook" "$HOME/.claude/hooks/review-gate.sh"
state="$HOME/.claude/review-gate"
repo="$tmp/repo"

git init -q --bare "$tmp/origin.git"
git clone -q "$tmp/origin.git" "$repo" 2>/dev/null
g() { git -C "$repo" "$@"; }
add() {
    mkdir -p "$(dirname "$repo/$1")"
    cat > "$repo/$1"
    g add -A
    g commit -qm "${2:-$1}"
}
echo 1 | add VERSION
g push -q origin main

# Each case starts on a new branch from origin's main.
n=0
fresh() { n=$((n + 1)); g checkout -q -B "t$n" origin/main; }

new="$state/new/s1"
claude() {
    rm -f "$new"
    (cd "$repo" && CLAUDECODE=1 CLAUDE_CODE_SESSION_ID=s1 bash -c "$1") \
        >/dev/null 2>&1
}
published() {
    git -C "$tmp/origin.git" cat-file -e "$(g rev-parse HEAD)" 2>/dev/null
}
asked() { claude "$1" && published && [ -s "$new" ]; }
unasked() { claude "$1" && published && [ ! -e "$new" ]; }
asks() { check "asks for a review: ${2:-$1}" asked "$1"; }
quiet() { check "asks for none: ${2:-$1}" unasked "$1"; }

fresh
seq 20 | add a.sh
quiet "git push" "20 lines"
seq 20 | add b.sh
echo 21 | add c.sh
asks "git push" "21 lines over two commits"
diff="$(cat "$new")"
check "the saved diff holds both commits" \
    test "$(grep -c '^commit ' "$diff")" = 2
check "and names the repo" grep -qx "Repo: $repo" "$diff"
check "and the tip" grep -qx "Tip: $(g rev-parse HEAD)" "$diff"
quiet "git push origin HEAD:again" "commits the remote has"

shape() { fresh; seq 30 | add "shape$n.sh"; asks "$@"; }
shape "git push origin HEAD --tags"
shape "git push --all origin"
shape "git push origin \"\$(git branch --show-current)\""
shape "B=\$(git branch --show-current)
    env -u FOO git push origin \$B:other 2>&1 | cat" \
    "a variable, a wrapper and a pipe"
shape "(cd /tmp && ls); git push" "a cd in a subshell first"
shape "cd / && git -C '$repo' push" "git -C from elsewhere"
shape "git branch -m renamed && git push -u origin renamed"
shape "git tag v1 && git push origin v1" "a tag on unseen commits"
fresh
asks "seq 30 > d.sh && git add -A && git commit -qm d && git push" \
    "commit and push in one call"
check "a deletion passes" claude "git push origin --delete t1"
check "and asks for nothing" test ! -e "$new"

fresh
seq 30 | add mine.sh
rm -f "$new"
check "the user's own push passes" git -C "$repo" push -q origin HEAD:mine
check "and asks for nothing" test ! -e "$new"

g worktree add -q -b wt "$tmp/wt" origin/main
seq 30 > "$tmp/wt/w.sh"
git -C "$tmp/wt" add -A
git -C "$tmp/wt" commit -qm w
claude "git -C '$tmp/wt' push"
check "a worktree's diff names the main checkout" \
    grep -qx "Repo: $repo" "$(cat "$new")"

fresh
seq 30 | add broken.sh
mv "$HOME/.claude/hooks/review-gate.sh" "$tmp/link"
quiet "git push" "a missing script, and the push still goes"
mv "$tmp/link" "$HOME/.claude/hooks/review-gate.sh"

fresh
seq 40 | add README.md
seq 40 | add docs/authors.txt
quiet "git push" "docs only"
for f in claude/hooks/a.sh .claude/hooks/a.py codex/hooks/a.sh \
    .githooks/pre-commit .husky/pre-push src/AuthProvider.tsx \
    src/useAuth.ts db/migrations/1.sql .github/workflows/ci.yml; do
    fresh
    echo "$f" | add "$f"
    asks "git push" "one line in $f"
done
fresh
echo x | add apps/web/hooks/useThing.ts
quiet "git push" "one line in a React hook"
fresh
seq 30 | add docs/tool.py
asks "git push" "code under docs/"

# The hook runs even when the push itself is turned down, so one request has
# to cover every retry of the same commits.
fresh
seq 30 | add b.py
turned_down() { ! claude "git push '$tmp/nowhere.git' HEAD"; }
git init -q --bare "$tmp/nowhere.git"
printf '#!/bin/sh\nexit 1\n' > "$tmp/nowhere.git/hooks/pre-receive"
chmod +x "$tmp/nowhere.git/hooks/pre-receive"
check "a push that the remote turns down fails" turned_down
check "and still asks for a review" test -s "$new"

git clone -q "$tmp/origin.git" "$tmp/other"
seq 50 > "$tmp/other/theirs.sh"
git -C "$tmp/other" add -A
git -C "$tmp/other" commit -qm theirs
git -C "$tmp/other" push -q origin main
g fetch -q origin
g rebase -q origin/main
sed 's/^7$/ 7/' "$repo/b.py" > "$tmp/b.py"
g branch keep
g reset -q --soft HEAD~1
add b.py amended < "$tmp/b.py"
asks "git push" "a whitespace-only amend"
g checkout -q keep
echo 2 > "$repo/VERSION"
g commit -qa --amend --no-edit
quiet "git push" "a retry, a clean rebase and a VERSION bump"

g checkout -q -B setup origin/main~1
seq 5 | add local.sh
g merge -q --no-ff -m merge origin/main
quiet "git push" "a merge of commits the remote has"

fresh
seq 30 | add c.py
quiet "REVIEW=skip git push" "REVIEW=skip"

# Side-branch commits count even when the merge drops what they changed.
fresh
g checkout -q -b side
seq 30 | add secret.env
g rm -q secret.env
g commit -qm "drop the secret"
g checkout -q "t$n"
g merge -q --no-ff -m merge side
asks "git push" "a side branch with no net change"

fresh
g checkout -q -b left
seq 30 | add left.sh
g checkout -q -b right origin/main
seq 30 | add right.sh
g checkout -q "t$n"
g merge -q --no-ff -m left left
g merge -q --no-ff -m right right
asks "git push" "two merged branches"
check "the tip is the pushed commit" \
    grep -qx "Tip: $(g rev-parse HEAD)" "$(cat "$new")"

fresh
echo x | add "$(printf 'claude/hooks/a\tb.sh')" odd
asks "git push" "a sensitive path that git quotes"

# Git updates no tracking ref for a URL that no remote is configured with.
fresh
ln -s "$tmp/origin.git" "$tmp/alias.git"
seq 30 | add d.py
g push -q "$tmp/alias.git" HEAD:fork
echo x | add e.sh
quiet "git push '$tmp/alias.git' HEAD:fork" "one line on a pushed branch"

for setting in log.abbrevCommit=true log.showRoot=false diff.noprefix=true \
    diff.renames=false log.showSignature=true color.ui=always; do
    rm -rf "$tmp/origin.git" "$tmp/root"
    git init -q --bare "$tmp/origin.git"
    git init -q "$tmp/root"
    repo="$tmp/root"
    g remote add origin "$tmp/origin.git"
    g config "${setting%=*}" "${setting#*=}"
    seq 30 | add "$setting.py"
    asks "git push origin HEAD" "a first push with $setting"
    quiet "git push origin HEAD:again" "and its second push"
done

rm -rf "$tmp/origin.git" "$tmp/root"
git init -q --bare --object-format=sha256 "$tmp/origin.git"
git init -q --object-format=sha256 "$tmp/root"
g remote add origin "$tmp/origin.git"
seq 30 | add f.py
asks "git push origin HEAD" "a SHA-256 repo"
quiet "git push origin HEAD:again" "and its second push"

remind() { jq -n --arg s "$1" '{session_id: $s}' | "$hook" remind; }
printf '%s\n' /x/a.diff /x/b.diff > "$new"
check "another session is asked nothing" test -z "$(remind s2)"
context="$(remind s1 | jq -r '.hookSpecificOutput |
    select(.hookEventName == "PostToolUse") | .additionalContext')"
check "the reminder names every diff" \
    test "$(grep -c '^/x/[ab]\.diff$' <<<"$context")" = 2
check "and the agent" grep -q 'isg-skills:refuter' <<<"$context"
check "it comes once" test -z "$(remind s1)"
check "and leaves nothing behind" test -z "$(ls "$state/new")"

guard() {
    jq -n --arg c "$1" '{tool_input: {command: $c}}' |
        "$hook" guard 2>/dev/null && echo 0 || echo $?
}
stops() { check "guard stops: $1" test "$(guard "$1")" = 2; }
leaves() { check "guard leaves: $1" test "$(guard "$1")" = 0; }
stops "git push origin x --no-verify"
stops $'git push origin x \\\n  --no-verify'
stops "git push origin x 2>&1 --no-verify"
stops $'# they don\'t work\ngit push --no-verify && echo \'ok\''
leaves "ls"
leaves "git push origin x"
leaves "git commit --no-verify -m x"

[ "$fails" -eq 0 ] || { echo "$fails failed"; exit 1; }
