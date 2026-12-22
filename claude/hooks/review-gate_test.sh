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

claude() { (cd "$repo" && CLAUDECODE=1 bash -c "$1") >/dev/null 2>"$tmp/err"; }
published() {
    git -C "$tmp/origin.git" cat-file -e "$(g rev-parse HEAD)" 2>/dev/null
}
refused() { ! claude "$1" && ! published; }
accepted() { claude "$1" && published; }
blocks() { check "blocks: ${2:-$1}" refused "$1"; }
allows() { check "allows: ${2:-$1}" accepted "$1"; }
diff_file() { grep -o "$state/pending/.*\.diff" "$tmp/err"; }
id() { basename "$(diff_file)" .diff; }
verdict() {
    jq -n --arg m "$1" '{last_assistant_message: $m}' | "$hook" record
}

fresh
seq 20 | add a.sh
allows "git push" "20 lines"
seq 20 | add b.sh
echo 21 | add c.sh
blocks "git push" "21 lines over two commits"
check "the saved diff holds both commits" \
    test "$(grep -c '^commit ' "$(diff_file)")" = 2
check "and names the repo" grep -qx "Repo: $repo" "$(diff_file)"
check "and the tip" grep -qx "Tip: $(g rev-parse HEAD)" "$(diff_file)"
check "the refusal asks for a visible agent" \
    grep -q "with the Agent tool" "$tmp/err"
blocks "git push origin HEAD --tags"
blocks "git push --all origin"
blocks "git push origin \"\$(git branch --show-current)\""
blocks "B=t$n; env -u FOO git push origin \$B:other 2>&1 | cat; exit 1" \
    "a variable, a wrapper and a pipe"
blocks "(cd /tmp && ls); git push" "a cd in a subshell first"
blocks "cd / && git -C '$repo' push" "git -C from elsewhere"
blocks "git branch -m renamed && git push -u origin renamed"
blocks "git tag v1 && git push origin v1" "a tag on unreviewed commits"
blocks "echo d > d.sh && git add -A && git commit -qm d && git push" \
    "commit and push in one call"
check "a deletion passes" claude "git push origin --delete t1"
check "a push of nothing new passes" claude "git push origin main"
check "the user's own push is never checked" \
    git -C "$repo" push -q origin HEAD:mine

fresh
seq 40 | add README.md
seq 40 | add docs/authors.txt
allows "git push" "docs only"
for f in claude/hooks/a.sh .claude/hooks/a.py codex/hooks/a.sh \
    .githooks/pre-commit .husky/pre-push src/AuthProvider.tsx \
    src/useAuth.ts db/migrations/1.sql .github/workflows/ci.yml; do
    fresh
    echo "$f" | add "$f"
    blocks "git push" "one line in $f"
done
fresh
echo x | add apps/web/hooks/useThing.ts
allows "git push" "one line in a React hook"
fresh
seq 30 | add docs/tool.py
blocks "git push" "code under docs/"

fresh
seq 30 | add b.py
blocks "git push" "30 lines"
one="$(id)"
verdict "VERDICT: fail $one"
blocks "git push" "after a fail"
verdict "VERDICT: pass $one"$'\n'"but then again"
blocks "git push" "after a verdict that isn't last"
verdict "VERDICT: pass $(printf '0%.0s' {1..40})"
blocks "git push" "after a pass for another diff"
verdict $'No findings.\n\n**VERDICT: pass '"$one"$'**\n'
check "a pass clears the pending files" test ! -e "$state/pending/$one.ids"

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
blocks "git push" "a whitespace-only amend"
g checkout -q keep
echo 2 > "$repo/VERSION"
g commit -qa --amend --no-edit
allows "git push" "a pass, a clean rebase and a VERSION bump"

g checkout -q -B setup origin/main~1
seq 5 | add local.sh
g merge -q --no-ff -m merge origin/main
allows "git push" "a merge of commits the remote has"

fresh
seq 30 | add c.py
allows "REVIEW=skip git push" "REVIEW=skip"

# Side-branch commits count even when the merge drops what they changed.
fresh
g checkout -q -b side
seq 30 | add secret.env
g rm -q secret.env
g commit -qm "drop the secret"
g checkout -q "t$n"
g merge -q --no-ff -m merge side
blocks "git push" "a side branch with no net change"

fresh
g checkout -q -b left
seq 30 | add left.sh
g checkout -q -b right origin/main
seq 30 | add right.sh
g checkout -q "t$n"
g merge -q --no-ff -m left left
g merge -q --no-ff -m right right
blocks "git push" "two merged branches"
check "the tip is the pushed commit" \
    grep -qx "Tip: $(g rev-parse HEAD)" "$(diff_file)"

fresh
echo x | add "$(printf 'claude/hooks/a\tb.sh')" odd
blocks "git push" "a sensitive path that git quotes"

# Git updates no tracking ref for a URL that no remote is configured with.
fresh
ln -s "$tmp/origin.git" "$tmp/alias.git"
seq 30 | add d.py
g push -q "$tmp/alias.git" HEAD:fork
echo x | add e.sh
allows "git push '$tmp/alias.git' HEAD:fork" "one line on a pushed branch"

for setting in log.abbrevCommit=true log.showRoot=false diff.noprefix=true \
    diff.renames=false log.showSignature=true color.ui=always; do
    rm -rf "$tmp/origin.git" "$tmp/root"
    git init -q --bare "$tmp/origin.git"
    git init -q "$tmp/root"
    repo="$tmp/root"
    g remote add origin "$tmp/origin.git"
    g config "${setting%=*}" "${setting#*=}"
    seq 30 | add "$setting.py"
    blocks "git push origin HEAD" "a first push with $setting"
    verdict "VERDICT: pass $(id)"
    allows "git push origin HEAD" "and its pass"
done

rm -rf "$tmp/origin.git" "$tmp/root"
git init -q --bare --object-format=sha256 "$tmp/origin.git"
git init -q --object-format=sha256 "$tmp/root"
g remote add origin "$tmp/origin.git"
seq 30 | add f.py
blocks "git push origin HEAD" "a SHA-256 repo"
verdict "VERDICT: pass $(id)"
allows "git push origin HEAD" "and its pass"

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
