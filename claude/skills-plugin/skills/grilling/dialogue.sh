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

# An allowlist: a record counts as the user's only where Claude Code marks
# it so (origin human, a rejection in toolUseResult), because any record
# type it adds later must not speak for the user by default.
jq -rs '
    def text:
        (if type == "string" then . else map(.text? // empty) | join("\n")
         end)
        | gsub("<system-reminder>[\\s\\S]*?</system-reminder>"; "")
        | gsub("^\\s+|\\s+$"; "");
    def line($who): text | select(. != "") | "\($who): \(.)\n";
    def tag($name):
        (capture("<\($name)>(?<v>[\\s\\S]*?)</\($name)>").v // "")
        | text;
    def ids($tool):
        [.[] | select(.type == "assistant") | .message.content[]?
         | select(.type == "tool_use" and .name == $tool) | .id];
    def rejection:
        type == "string"
        and (. == "User rejected tool use"
             or startswith("Error: The user doesn'"'"'t want to proceed")
             or startswith("The user doesn'"'"'t want to take this action"));

    ids("AskUserQuestion") as $asks
    | ids("ExitPlanMode") as $plans
    | .[]
    | select((.isSidechain | not) and (.isMeta | not)
             and (.isCompactSummary | not))
    | if .type == "attachment" then
        .attachment
        | select(.type == "queued_command" and .commandMode == "prompt"
                 and .origin.kind == "human")
        | .prompt | line("user")
      elif .type == "assistant" then
        .message.content
        | if type == "string" then line("assistant")
          else .[]
            | if .type == "text" then .text | line("assistant")
              elif .type == "tool_use" and .name == "AskUserQuestion" then
                .input.questions
                | map(.question,
                      (.options // [] | map("  - \(.label)") | .[]))
                | join("\n") | line("asked")
              else empty end
          end
      elif .type != "user" then empty
      elif .origin.kind == "human" then .message.content | line("user")
      elif (.message.content | type) == "string" then
        .message.content
        | if startswith("<command-name>") then
            [tag("command-name"), tag("command-args")]
            | map(select(. != "")) | join(" ") | line("user")
          elif startswith("<bash-input>") then
            "! " + tag("bash-input") | line("user")
          else empty end
      else
        .toolUseResult as $result
        | .message.content[]
        | select(.type == "tool_result")
        | if .is_error and ($result | rejection) then
            .content | text | (split("the user said:")[1] // "") | text
            | if . == "" then "answered: rejected\n"
              else "answered: rejected: \(.)\n" end
          elif .is_error then empty
          elif .tool_use_id | IN($asks[]) then .content | line("answered")
          elif .tool_use_id | IN($plans[]) then "answered: plan approved\n"
          else empty end
      end
' "$transcript"
