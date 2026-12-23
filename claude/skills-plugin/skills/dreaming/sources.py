#!/usr/bin/env python3
"""Find what a dream can read: the user's words, by project.

list               every project: words, sessions, dates, memory stores
plans PROJECT...   the plans written in its sessions
said PROJECT...    print what the user typed there, oldest first

A project is a repo with its worktrees and subfolders, a folder outside git,
or a folder that is gone. Reads ~/.rcstate (every machine) and the live logs,
and never the notes vault.
"""

import argparse
import json
import os
import re
import subprocess
import sys
from dataclasses import dataclass
from datetime import datetime, timezone
from functools import lru_cache
from pathlib import Path
from typing import Iterator, Optional

HOME = Path.home()
CLAUDE = HOME / ".claude"
CODEX = Path(os.environ.get("CODEX_HOME") or HOME / ".codex")
RCSTATE = HOME / ".rcstate"
STATE = ".dream.json"
TEMP = ("/tmp/", "/private/", "/var/folders/")

ARGS = re.compile(r"<command-args>(.*?)</command-args>", re.DOTALL)
REJECTED = "Error: The user doesn't want to proceed"
PASTE = re.compile(
    r"<pasted_content.*?</pasted_content[^>]*>"
    r"|\[(?:Pasted text|Image|\.\.\.Truncated text)[^\]]*\]",
    re.DOTALL,
)
# A resumed session copies old prompts under a new id, at the same time.
SAME_MOMENT = 5
PASTE_MOMENT = 120


@dataclass
class Said:
    time: float
    source: str
    session: str
    folder: str
    text: str


def slug(folder: str) -> str:
    return re.sub(r"[^A-Za-z0-9]", "-", folder)


def under(folder: str, root: str) -> bool:
    return folder == root or folder.startswith(root.rstrip("/") + "/")


@lru_cache(maxsize=None)
def vaults() -> frozenset[str]:
    found = {str(HOME / "palace")}
    if os.environ.get("PALACE_DIR"):
        found.add(os.environ["PALACE_DIR"])
    try:
        found.add(
            subprocess.run(
                ["plc", "config"], capture_output=True, text=True, timeout=5
            ).stdout.strip()
        )
    except (OSError, subprocess.TimeoutExpired):
        pass
    found = {f for f in found if f.startswith("/")}
    return frozenset(found | {os.path.realpath(f) for f in found})


def in_vault(folder: str) -> bool:
    return any(
        under(f, v)
        for v in vaults()
        for f in (folder, os.path.realpath(folder))
    )


def vault_slug(name: str) -> bool:
    return any(
        name == slug(v) or name.startswith(slug(v) + "-") for v in vaults()
    )


@lru_cache(maxsize=None)
def project(folder: str) -> str:
    """The project a working directory belongs to, "" when it has none."""
    if not folder.startswith("/") or in_vault(folder):
        return ""
    if folder.startswith(TEMP) and not under(folder, str(HOME)):
        return ""
    here = Path(folder)
    gone = here
    while not here.is_dir():
        gone, here = here, here.parent
    if gone != here and here in (HOME, *HOME.parents):
        return str(gone)
    git = subprocess.run(
        ["git", "-C", str(here), "rev-parse", "--path-format=absolute",
         "--git-common-dir"],
        capture_output=True,
        text=True,
    ).stdout.strip()
    if git:
        root = git[: -len("/.git")] if git.endswith("/.git") else git
        return "" if in_vault(root) else root
    if HOME in here.parents:
        return str(HOME / here.relative_to(HOME).parts[0])
    return str(here)


def records(path: Path) -> Iterator[dict]:
    if not path.is_file():
        return
    with path.open(errors="replace") as lines:
        for line in lines:
            try:
                record = json.loads(line)
            except json.JSONDecodeError:
                continue
            if isinstance(record, dict):
                yield record


def seconds(stamp: str) -> float:
    when = datetime.fromisoformat(stamp.replace("Z", "+00:00"))
    if when.tzinfo is None:
        when = when.astimezone()
    return when.timestamp()


def machines() -> list[Path]:
    return sorted(p.parent for p in RCSTATE.glob("*/claude"))


def claude_history(path: Path, source: str) -> Iterator[Said]:
    for r in records(path):
        text = r.get("display") or ""
        if text.startswith("/"):
            text = text.partition(" ")[2]
        yield Said(
            (r.get("timestamp") or 0) / 1000,
            source,
            r.get("sessionId") or "",
            r.get("project") or "",
            text.strip(),
        )


def header(path: Path) -> dict[str, str]:
    """The metadata block that opens a rendered conversation."""
    out = {}
    with path.open(errors="replace") as lines:
        for line in lines:
            if line.startswith("───"):
                break
            key, colon, value = line.partition(" : ")
            if colon:
                out[key.strip()] = value.strip()
    return out


def codex_folders() -> dict[str, str]:
    out = {}
    for path in RCSTATE.glob("*/codex/conversations/*/*.txt"):
        if not vault_slug(path.parent.name):
            head = header(path)
            out[head.get("session", "")] = head.get("cwd", "")
    for path in (CODEX / "sessions").rglob("rollout-*.jsonl"):
        meta = next(records(path), {}).get("payload") or {}
        out[meta.get("id", "")] = meta.get("cwd", "")
    return out


def codex_history(
    path: Path, source: str, folders: dict[str, str]
) -> Iterator[Said]:
    for r in records(path):
        session = r.get("session_id") or ""
        yield Said(
            r.get("ts") or 0,
            source,
            session,
            folders.get(session, ""),
            (r.get("text") or "").strip(),
        )


def replied(entry: dict) -> str:
    """The user's answers to questions, or their words on a rejected call."""
    result = entry.get("toolUseResult")
    if isinstance(result, dict) and isinstance(result.get("answers"), dict):
        notes = result.get("annotations") or {}
        out = []
        for question, answer in result["answers"].items():
            note = (notes.get(question) or {}).get("notes")
            out.append(f"[answered] {answer} [asked] {question[:120]}")
            out += [f"[note] {note}"] if note else []
        return "\n".join(out)
    if not isinstance(result, str) or not result.startswith(REJECTED):
        return ""
    for block in entry["message"]["content"]:
        text = block.get("content")
        if block.get("is_error") and isinstance(text, str):
            words = text.partition("the user said:")[2]
            # Claude Code appends a note of its own to the user's words.
            words = words.partition("\n\nNote: The user's next message")[0]
            return f"[rejected] {words.strip()}" if words.strip() else ""
    return ""


def typed(entry: dict) -> str:
    """The text the user typed in a transcript entry, or an empty string.

    Only what Claude Code marks as human counts, and slash command arguments:
    scripts, agents and notifications write user entries too.
    """
    if any(entry.get(k) for k in ("isMeta", "isSidechain", "isCompactSummary")):
        return ""
    source = entry
    content = (entry.get("message") or {}).get("content")
    if entry.get("type") == "attachment":
        # What the user types while Claude works is stored here.
        source = entry.get("attachment") or {}
        if source.get("commandMode") != "prompt":
            return ""
        content = source.get("prompt")
    elif entry.get("type") != "user":
        return ""
    elif entry.get("toolUseResult"):
        return replied(entry)
    if isinstance(content, list):
        content = "\n".join(
            b["text"] for b in content if b.get("type") == "text"
        )
    text = (content or "").strip()
    if text.startswith("<command-"):
        args = ARGS.search(text)
        return args[1].strip() if args else ""
    origin = source.get("origin")
    human = isinstance(origin, dict) and origin.get("kind") == "human"
    return text if human else ""


def transcripts() -> Iterator[Path]:
    for path in sorted((CLAUDE / "projects").glob("*/*.jsonl")):
        if not vault_slug(path.parent.name):
            yield path


def live_claude() -> Iterator[Said]:
    for path in transcripts():
        for entry in records(path):
            text = typed(entry)
            if text and entry.get("timestamp"):
                yield Said(
                    seconds(entry["timestamp"]),
                    "live/transcripts",
                    entry.get("sessionId") or path.stem,
                    entry.get("cwd") or "",
                    text,
                )


def everything() -> Iterator[Said]:
    folders = codex_folders()
    for machine in machines():
        name = machine.name
        yield from claude_history(
            machine / "claude/history.jsonl", f"{name}/claude"
        )
        yield from codex_history(
            machine / "codex/history.jsonl", f"{name}/codex", folders
        )
    yield from claude_history(CLAUDE / "history.jsonl", "live/claude")
    yield from codex_history(CODEX / "history.jsonl", "live/codex", folders)
    yield from live_claude()


def statements(projects: Optional[set[str]] = None) -> list[list[Said]]:
    """Each thing said once, as the list of its copies, oldest first."""
    kept = [
        s
        for s in everything()
        if s.text
        and project(s.folder)
        and (projects is None or project(s.folder) in projects)
    ]
    kept.sort(key=lambda s: s.time)
    groups: list[list[Said]] = []
    by_text: dict[str, list[list[Said]]] = {}
    for s in kept:
        text = " ".join(PASTE.sub(" ", s.text).split())
        for group in reversed(by_text.get(text, [])):
            apart = s.time - group[-1].time
            same_session = any(s.session == g.session for g in group)
            if apart <= SAME_MOMENT or (
                same_session and (text or apart <= PASTE_MOMENT)
            ):
                group.append(s)
                break
        else:
            group = [s]
            groups.append(group)
            by_text.setdefault(text, []).append(group)
    return groups


def load_state(store: Path) -> dict:
    path = store / STATE
    if not path.is_file():
        return {}
    try:
        return json.loads(path.read_text())
    except json.JSONDecodeError as err:
        sys.exit(f"{path}: {err}")


def unread(group: list[Said], state: dict, depth: str) -> bool:
    if project(group[0].folder) not in state.get("folders", []):
        return True
    marks = state.get("read", {}).get(depth, {})
    return not any(
        s.source in marks and s.time <= seconds(marks[s.source]) for s in group
    )


def iso(time: float) -> str:
    when = datetime.fromtimestamp(time, timezone.utc)
    return when.isoformat(timespec="milliseconds").replace("+00:00", "Z")


def stores() -> dict[str, list[Path]]:
    """Memory stores by project slug; rcstate's copy only when none is live."""
    out: dict[str, list[Path]] = {}
    for path in sorted((CLAUDE / "projects").glob("*/memory")):
        if any(path.glob("*.md")) and not vault_slug(path.parent.name):
            out[path.parent.name] = [path]
    for path in sorted(RCSTATE.glob("*/claude/memory/*")):
        if any(path.glob("*.md")) and not vault_slug(path.name):
            if not any(under(str(p), str(CLAUDE)) for p in
                       out.get(path.name, [])):
                out.setdefault(path.name, []).append(path)
    return out


def list_projects(_: argparse.Namespace) -> None:
    groups: dict[str, list[list[Said]]] = {}
    slugs: dict[str, str] = {}
    for group in statements():
        groups.setdefault(project(group[0].folder), []).append(group)
        for s in group:
            slugs[slug(s.folder)] = project(s.folder)
    slugs.update({slug(root): root for root in groups})
    left = stores()
    for root, said_there in sorted(
        groups.items(), key=lambda item: -len(item[1])
    ):
        live = CLAUDE / "projects" / slug(root) / "memory"
        state = load_state(live)
        sessions = {g[0].session for g in said_there}
        first, last = said_there[0][0].time, said_there[-1][0].time
        unseen = " ".join(
            f"{sum(unread(g, state, depth) for g in said_there)} {depth}"
            for depth in ("normal", "deep")
        )
        gone = "" if Path(root).is_dir() else "  GONE"
        print(f"{root}{gone}")
        print(
            f"    {len(said_there)} said in {len(sessions)} sessions,"
            f" {iso(first)[:10]} to {iso(last)[:10]}; unread: {unseen}"
        )
        for name in [n for n in left if slugs.get(n) == root]:
            for path in left.pop(name):
                loaded = path == live and not gone
                count = len(list(path.glob("*.md")))
                mark = "store" if loaded else "left behind"
                print(f"    {mark}: {path} ({count} files)")
    for name, paths in left.items():
        for path in paths:
            print(f"unknown project, left behind: {path}")


def plans(args: argparse.Namespace) -> None:
    projects = named_projects(args.projects)
    found: set[str] = set()
    live = re.compile(
        r'"(?:file_path|planFilePath)":"[^"]*/plans/([^"/]+\.md)"'
    )
    rendered = re.compile(r"^\s*\[(?:Write|Edit)\] \S*/plans/([^/\s]+\.md)")
    for path in transcripts():
        # A session keeps its project; its first folder names it.
        cwd = next((e["cwd"] for e in records(path) if e.get("cwd")), "")
        if project(cwd) in projects:
            found.update(live.findall(path.read_text(errors="replace")))
    for path in RCSTATE.glob("*/claude/conversations/*/*.txt"):
        if vault_slug(path.parent.name):
            continue
        if project(header(path).get("cwd", "")) in projects:
            with path.open(errors="replace") as lines:
                found.update(m[1] for m in map(rendered.match, lines) if m)
    for name in sorted(found):
        homes = [CLAUDE / "plans", *sorted(RCSTATE.glob("*/claude/plans"))]
        path = next((h / name for h in homes if (h / name).is_file()), None)
        if path:
            print(path)


def named_projects(names: list[str]) -> set[str]:
    projects = {project(os.path.abspath(name)) for name in names}
    if "" in projects:
        sys.exit("a project is in the notes vault or a temporary folder")
    return projects


def said(args: argparse.Namespace) -> None:
    projects = named_projects(args.projects)
    state = load_state(args.store) if args.store else {}
    since = seconds(args.since) if args.since else 0
    groups = statements(projects)
    for group in groups:
        first = group[0]
        if first.time < since or not unread(group, state, args.depth):
            continue
        # The fullest copy: history shortens pastes, transcripts hold them.
        text = " ".join(max((s.text for s in group), key=len).split())
        if len(text) > args.width:
            text = text[: args.width] + " [cut]"
        tool = "codex" if first.source.endswith("codex") else "claude"
        print(iso(first.time), tool, first.session[:8], text)
    if args.marks:
        marks = dict(state.get("read", {}).get(args.depth, {}))
        for s in (s for group in groups for s in group):
            if s.source not in marks or s.time > seconds(marks[s.source]):
                marks[s.source] = iso(s.time)
        known = set(state.get("folders", [])) | projects
        args.marks.write_text(
            json.dumps({"read": marks, "folders": sorted(known)}, indent=1)
        )


def main() -> None:
    parser = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("list").set_defaults(run=list_projects)
    p = sub.add_parser("plans")
    p.add_argument("projects", nargs="+")
    p.set_defaults(run=plans)
    p = sub.add_parser("said")
    p.add_argument("projects", nargs="+")
    p.add_argument("--store", type=Path, help="skip what past dreams read")
    p.add_argument("--depth", choices=("normal", "deep"), default="normal")
    p.add_argument("--since", help="a date or a time")
    p.add_argument("--width", type=int, default=400)
    p.add_argument("--marks", type=Path, help="write how far this read")
    p.set_defaults(run=said)
    args = parser.parse_args()
    args.run(args)


if __name__ == "__main__":
    main()
