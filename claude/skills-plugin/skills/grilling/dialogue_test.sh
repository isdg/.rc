#!/usr/bin/env bash
# Exercises dialogue.sh against a transcript shaped like Claude Code's.
set -euo pipefail

script="$(readlink -f "$(dirname "${BASH_SOURCE[0]}")/dialogue.sh")"
tmp="$(mktemp -d)"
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

user() { jq -nc --argjson c "$1" '{type: "user", message: {content: $c}}'; }
said() {
    jq -nc --argjson c "$1" '{type: "assistant", message: {content: $c}}'
}

mkdir -p "$tmp/home/.claude/projects/-some-repo"
transcript="$tmp/home/.claude/projects/-some-repo/s1.jsonl"
{
    user '"<system-reminder>CLAUDE.md here</system-reminder>plan the cache"'
    jq -nc '{type: "attachment", attachment: "noise"}'
    said '[{"type": "text", "text": "Reading the code first."},
           {"type": "tool_use", "id": "b1", "name": "Bash",
            "input": {"command": "ls"}}]'
    user '[{"type": "tool_result", "tool_use_id": "b1",
            "content": "BASH OUTPUT"}]'
    said '[{"type": "tool_use", "id": "q1", "name": "AskUserQuestion",
            "input": {"questions": [
              {"question": "Q1 - Evict by size or age?",
               "options": [{"label": "Size (Recommended)"},
                           {"label": "Age"}]}]}}]'
    user '[{"type": "tool_result", "tool_use_id": "q1",
            "content": "answered: \"Q1\"=\"Age\""}]'
    said '[{"type": "tool_use", "id": "p1", "name": "ExitPlanMode",
            "input": {"plan": "PLAN DRAFT"}}]'
    user '[{"type": "tool_result", "tool_use_id": "p1", "is_error": true,
            "content": [{"type": "text", "text": "keep the TTL at 5m"}]}]'
    said '[{"type": "tool_use", "id": "e1", "name": "Edit", "input": {}}]'
    user '[{"type": "tool_result", "tool_use_id": "e1", "is_error": true,
            "content": "The user doesn'"'"'t want to proceed. said: no"}]'
    jq -nc '{type: "user", isSidechain: true,
             message: {content: "SUBAGENT PROMPT"}}'
    jq -nc '{type: "user", origin: {kind: "task-notification"},
             message: {content: "<task-notification>LOOKUP REPORT"}}'
    jq -nc '{type: "user", origin: {kind: "peer"},
             message: {content: "PEER MESSAGE"}}'
    user '"<local-command-stdout>RELOADED</local-command-stdout>"'
    jq -nc '{type: "user", origin: {kind: "human"},
             message: {content: "go on"}}'
    said '[{"type": "tool_use", "id": "q2", "name": "AskUserQuestion",
            "input": {"questions": [{"question": "Q2 - Bad call?"}]}}]'
    user '[{"type": "tool_result", "tool_use_id": "q2", "is_error": true,
            "content": "<tool_use_error>INPUT INVALID</tool_use_error>"}]'
    said '[{"type": "tool_use", "id": "p2", "name": "ExitPlanMode",
            "input": {"plan": "PLAN DRAFT"}}]'
    user '[{"type": "tool_result", "tool_use_id": "p2",
            "content": "User has approved your plan. APPROVED PLAN TEXT"}]'
    jq -nc '{type: "user", isCompactSummary: true,
             isVisibleInTranscriptOnly: true,
             message: {content: "COMPACT SUMMARY"}}'
    jq -nc '{type: "user", isMeta: true,
             message: {content: [{type: "text", text: "SKILL BODY"}]}}'
    user '[{"type": "text", "text": "<system-reminder>x</system-reminder>"}]'
} > "$transcript"

out="$(bash "$script" "$transcript")"
has() { grep -qF -- "$1" <<< "$out"; }
lacks() { ! grep -qF -- "$1" <<< "$out"; }

check "keeps the user's prompt" has 'user: plan the cache'
check "drops system reminders" lacks 'CLAUDE.md here'
check "keeps the assistant's text" has 'assistant: Reading the code first.'
check "keeps the question" has 'asked: Q1 - Evict by size or age?'
check "keeps the options" has '- Age'
check "keeps the answer" has 'answered: "Q1"="Age"'
check "keeps plan feedback" has 'answered: keep the TTL at 5m'
check "keeps a refusal's words" has 'said: no'
check "drops other tool output" lacks 'BASH OUTPUT'
check "drops the plan draft" lacks 'PLAN DRAFT'
check "drops subagent records" lacks 'SUBAGENT PROMPT'
check "drops injected skill bodies" lacks 'SKILL BODY'
check "drops compaction summaries" lacks 'COMPACT SUMMARY'
check "drops other records" lacks 'noise'
check "drops task notifications" lacks 'LOOKUP REPORT'
check "drops other sessions' messages" lacks 'PEER MESSAGE'
check "drops command output" lacks 'RELOADED'
check "keeps a prompt marked human" has 'user: go on'
check "drops a question's tool error" lacks 'INPUT INVALID'
check "keeps an approval" has 'answered: plan approved'
check "drops the approved plan's text" lacks 'APPROVED PLAN TEXT'
check "drops a message that was only a reminder" \
    test "$(grep -c '^user:' <<< "$out")" -eq 2

found="$(HOME="$tmp/home" CLAUDE_CODE_SESSION_ID=s1 bash "$script")"
check "finds the session's transcript" test "$found" = "$out"

refuses() { ! env "$@" bash "$script" > /dev/null 2>&1; }
check "fails outside a session" refuses -u CLAUDE_CODE_SESSION_ID
check "fails on an unknown session" \
    refuses HOME="$tmp/home" CLAUDE_CODE_SESSION_ID=s9

[ "$fails" -eq 0 ]
