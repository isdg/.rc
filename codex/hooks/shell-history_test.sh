#!/usr/bin/env bash
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT

export CODEX_HOME="$scratch"
history="$CODEX_HOME/codex.zsh_history"

jq -n '{tool_input: {}}' | python3 "$here/shell-history.py"
[ ! -e "$history" ]

for command in 'printf "%s\n" café' $'echo first\necho last' 'arg\  ' 'echo separate'; do
    jq -n --arg command "$command" '{tool_input: {$command}}' |
        python3 "$here/shell-history.py"
done

diff -u <(printf '%s\n' \
    ': timestamp:0;printf "%s\n" café' \
    ': timestamp:0;echo first\' \
    'echo last' \
    ': timestamp:0;arg\   ' \
    ': timestamp:0;echo separate') \
    <(sed -E 's/^: [[:digit:]]+:0;/: timestamp:0;/' "$history")

python3 - "$history" <<'PY'
from pathlib import Path
import sys

assert Path(sys.argv[1]).stat().st_mode & 0o777 == 0o600
PY

echo "Codex shell history passed"
