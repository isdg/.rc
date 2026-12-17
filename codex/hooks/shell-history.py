import fcntl
import json
import os
from pathlib import Path
import sys
import time


command = json.load(sys.stdin)["tool_input"].get("command")
if not isinstance(command, str) or not command:
    sys.exit(0)

codex_dir = Path(os.environ.get("CODEX_HOME") or Path.home() / ".codex")
entry = command.replace("\n", "\\\n")
# zsh uses a space to distinguish a final backslash from a continuation.
if entry.rstrip(" ").endswith("\\"):
    entry += " "

os.umask(0o077)
with (codex_dir / "codex.zsh_history").open("a", encoding="utf-8") as history:
    fcntl.flock(history, fcntl.LOCK_EX)
    history.write(f": {int(time.time())}:0;{entry}\n")
