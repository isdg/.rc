#!/usr/bin/env python3
"""Check, stage and swap a Claude Code memory store.

check STORE          report index drift; exits 1 when it finds any
said PROJECT...      print what the user typed in a project's sessions
stage STORE WORK     copy the store to WORK/old and WORK/new
apply STORE WORK     back the store up, then put WORK/new in its place
"""

import argparse
import json
import re
import shutil
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

INDEX = "MEMORY.md"
# Claude Code loads the index up to 200 lines or 25 KB; the rest is dropped.
MAX_LINES = 200
MAX_BYTES = 25_000
NEAR = 0.8
LINK = re.compile(r"\]\((?:\./)?([^():\s]+\.md)\)")
WIKI = re.compile(r"\[\[([^\[\]|#\n]+)")
ARGS = re.compile(r"<command-args>(.*?)</command-args>", re.DOTALL)

REJECTED = "Error: The user doesn't want to proceed"

NAME = re.compile(r"---\n(?:(?!---).*\n)*?name: *[\"']?([^\"'\n]+?)[\"']? *\n")


def snapshot(store: Path) -> dict[str, bytes]:
    return {
        str(p.relative_to(store)): p.read_bytes()
        for p in store.rglob("*")
        if p.is_file()
    }


def reachable(store: Path, notes: set[str]) -> set[str]:
    """Notes the index leads to, directly or through another note."""
    # A [[link]] holds a note's `name:`, which may differ from its filename.
    by_name = {n[:-3]: n for n in notes}
    for note in sorted(notes):
        if name := NAME.match((store / note).read_text(errors="replace")):
            by_name.setdefault(name[1], note)
    seen, queue = set(), [INDEX]
    while queue:
        text = (store / queue.pop()).read_text(errors="replace")
        names = set(LINK.findall(text))
        names |= {by_name.get(n.strip()) for n in WIKI.findall(text)}
        found = (names & notes) - seen
        seen |= found
        queue += found
    return seen


def broken(store: Path) -> list[str]:
    index = store / INDEX
    if not index.is_file():
        return [f"no {INDEX}"]
    linked = set(LINK.findall(index.read_text(errors="replace")))
    notes = {str(p.relative_to(store)) for p in store.rglob("*.md")} - {INDEX}
    out = [
        f"unreachable: {n}" for n in sorted(notes - reachable(store, notes))
    ]
    out += [f"dead link: {n}" for n in sorted(linked - notes - {INDEX})]
    out += [
        f"NUL byte: {n}"
        for n in sorted(notes | {INDEX})
        if b"\0" in (store / n).read_bytes()
    ]
    return out


def oversized(store: Path) -> list[str]:
    index = store / INDEX
    raw = index.read_bytes() if index.is_file() else b""
    return [
        f"index size: {size} of {limit} {unit}"
        for size, limit, unit in (
            (len(raw.splitlines()), MAX_LINES, "lines"),
            (len(raw), MAX_BYTES, "bytes"),
        )
        if size > limit * NEAR
    ]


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


def said(projects: list[Path], days: int, width: int) -> None:
    since = datetime.now(timezone.utc) - timedelta(days=days)
    seen = set()
    for project in projects:
        for log in sorted(project.glob("*.jsonl")):
            if log.stat().st_mtime < since.timestamp():
                continue
            # A resumed session copies the entries of the one it continues.
            with log.open(errors="replace") as lines:
                for line in lines:
                    try:
                        entry = json.loads(line)
                    except json.JSONDecodeError:
                        continue
                    if not isinstance(entry, dict):
                        continue
                    uuid = entry.get("uuid")
                    if uuid in seen:
                        continue
                    if uuid:
                        seen.add(uuid)
                    text = typed(entry)
                    when = entry.get("timestamp", "")
                    if text and when >= since.isoformat():
                        text = " ".join(text.split())
                        if len(text) > width:
                            text = text[:width] + " [cut]"
                        print(f"{when[:10]} {log.stem[:8]} {text}")


def stage(store: Path, work: Path) -> None:
    if store in (work, *work.parents):
        sys.exit("WORK must be outside the store")
    work.mkdir(parents=True)
    shutil.copytree(store, work / "old")
    shutil.copytree(work / "old", work / "new")


def apply(store: Path, work: Path) -> Path:
    old, new = work / "old", work / "new"
    if found := broken(new):
        sys.exit("the new store has problems:\n" + "\n".join(found))
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    backup = store.with_name(f"{store.name}.{stamp}.bak")
    incoming = store.with_name(f"{store.name}.{stamp}.new")
    staged = snapshot(old)
    shutil.copytree(new, incoming)
    store.rename(backup)
    # Compared once moved, so a write during the copy can't slip through.
    try:
        moved = snapshot(backup) != staged
    except BaseException:
        backup.rename(store)
        shutil.rmtree(incoming)
        raise
    try:
        (backup if moved else incoming).rename(store)
    except OSError as err:
        sys.exit(f"{err}\nold store: {backup}\nnew store: {incoming}")
    if moved:
        shutil.rmtree(incoming)
        sys.exit("the store changed since it was staged: stage it again")
    return backup


def main() -> None:
    parser = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("check").add_argument("store", type=Path)
    p = sub.add_parser("said")
    p.add_argument("projects", type=Path, nargs="+")
    p.add_argument("--days", type=int, default=30)
    p.add_argument("--width", type=int, default=400)
    for name in ("stage", "apply"):
        p = sub.add_parser(name)
        p.add_argument("store", type=Path)
        p.add_argument("work", type=Path)
    args = parser.parse_args()

    if args.cmd == "said":
        said(args.projects, args.days, args.width)
        return
    store = args.store.resolve()
    if not store.is_dir():
        sys.exit(f"no such store: {store}")
    if args.cmd == "check":
        found = broken(store) + oversized(store)
        print("\n".join(found) or "ok")
        sys.exit(bool(found))
    work = args.work.resolve()
    if args.cmd == "stage":
        stage(store, work)
    else:
        print(f"backup: {apply(store, work)}")


if __name__ == "__main__":
    main()
