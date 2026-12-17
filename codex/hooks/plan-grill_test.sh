#!/usr/bin/env bash
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
hook="$here/plan-grill.sh"

bash "$hook" <<<'{"hook_event_name":"UserPromptSubmit","permission_mode":"plan"}' |
    jq -e '.hookSpecificOutput |
        .hookEventName == "UserPromptSubmit" and
        (.additionalContext | contains("isg-codex-skills:grilling"))' \
    >/dev/null

for payload in \
    '{"hook_event_name":"UserPromptSubmit","permission_mode":"default"}' \
    '{"hook_event_name":"PostToolUse","permission_mode":"plan"}'; do
    result="$(bash "$hook" <<<"$payload")"
    [ -z "$result" ]
done

echo "Codex plan hook passed"
