#!/usr/bin/env bash
# The dialogue of a Claude Code session as plain text: what was said, asked
# and answered, without tool output. Input for the plan-refuter agent.
#   dialogue.sh [transcript.jsonl]    default: this session's transcript
set -euo pipefail

if [ $# -gt 0 ]; then
    transcript="$1"
else
    id="${CLAUDE_CODE_SESSION_ID:?not in a Claude Code session}"
    set -- "$HOME"/.claude/projects/*/"$id.jsonl"
    [ -f "$1" ] || { echo "dialogue.sh: no transcript for $id" >&2; exit 1; }
    transcript="$1"
fi

# Only the user's own words count: no injected text (isMeta), no retelling
# (compaction), no notification or other session's message posing as the
# user, no command output; an approved plan's result repeats the plan.
jq -rs '
    def body:
        (if type == "string" then . else map(.text? // empty) | join("\n")
         end)
        | gsub("<system-reminder>[\\s\\S]*?</system-reminder>"; "")
        | gsub("^\\s+|\\s+$"; "");
    def noise:
        test("^<(task-notification|local-command-std(out|err)"
             + "|bash-std(out|err)|tool_use_error)>");
    def line($who):
        body | select(. != "" and (noise | not)) | "\($who): \(.)\n";
    def ids($tool):
        [.[] | select(.type == "assistant") | .message.content[]?
         | select(.type == "tool_use" and .name == $tool) | .id];

    ids("AskUserQuestion") as $asks
    | ids("ExitPlanMode") as $plans
    | .[]
    | select((.type == "user" or .type == "assistant")
             and (.isSidechain | not) and (.isMeta | not)
             and (.isCompactSummary | not)
             and (.origin.kind // "human") == "human")
    | .type as $who
    | .message.content
    | if type == "string" then line($who)
      else .[]
        | if .type == "text" then .text | line($who)
          elif .type == "tool_use" and .name == "AskUserQuestion" then
            .input.questions
            | map(.question,
                  (.options // [] | map("  - \(.label)") | .[]))
            | join("\n") | line("asked")
          elif .type != "tool_result" then empty
          elif .tool_use_id | IN($plans[]) then
            if .is_error then .content | line("answered")
            else "answered: plan approved\n" end
          elif (.tool_use_id | IN($asks[]))
               or (.content | body | startswith("The user doesn")) then
            .content | line("answered")
          else empty end
      end
' "$transcript"
