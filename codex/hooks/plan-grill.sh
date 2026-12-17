#!/usr/bin/env bash
set -euo pipefail

nudge="Use the isg-codex-skills:grilling skill before drafting a plan. \
Follow it until the user confirms the decisions."

jq --arg nudge "$nudge" '
    select(.hook_event_name == "UserPromptSubmit" and
           .permission_mode == "plan")
    | {hookSpecificOutput: {
        hookEventName: .hook_event_name, additionalContext: $nudge
    }}
'
