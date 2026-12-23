#!/usr/bin/env python3
"""Check, stage and swap a Claude Code memory store.

check STORE          report index drift; exits 1 when it finds any
stage STORE WORK     copy the store to WORK/old and WORK/new
apply STORE WORK     back the store up, then put WORK/new in its place
remember STORE FILE  save FILE as what past dreams of the store read
"""

import argparse
import json
import re
import shutil
import sys
from datetime import datetime
from pathlib import Path

INDEX = "MEMORY.md"
STATE = ".dream.json"
# Claude Code loads the index up to 200 lines or 25 KB; the rest is dropped.
MAX_LINES = 200
MAX_BYTES = 25_000
NEAR = 0.8
LINK = re.compile(r"\]\((?:\./)?([^():\s]+\.md)\)")
WIKI = re.compile(r"\[\[([^\[\]|#\n]+)")
NAME = re.compile(r"---\n(?:(?!---).*\n)*?name: *[\"']?([^\"'\n]+?)[\"']? *\n")


def snapshot(store: Path) -> dict[str, bytes]:
    return {
        str(p.relative_to(store)): p.read_bytes()
        for p in store.rglob("*")
        if p.is_file() and p.name != STATE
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
        # The state is not a note: a dream saves it on its own, at any time.
        (incoming / STATE).unlink(missing_ok=True)
        if (backup / STATE).is_file():
            shutil.copy2(backup / STATE, incoming / STATE)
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


def strings(value: object) -> bool:
    return isinstance(value, list) and all(isinstance(v, str) for v in value)


def valid(state: object) -> bool:
    if not isinstance(state, dict):
        return False
    read = state.get("read")
    rejected = state.get("rejected")
    try:
        for marks in read.values():
            for time in marks.values():
                datetime.fromisoformat(time.replace("Z", "+00:00"))
    except (AttributeError, ValueError):
        return False
    return (
        set(state) == {"read", "folders", "queued", "rejected"}
        and set(read) <= {"normal", "deep"}
        and strings(state["folders"])
        and strings(state["queued"])
        and isinstance(rejected, list)
        and all(
            isinstance(r, dict)
            and isinstance(r.get("date"), str)
            and isinstance(r.get("proposal"), str)
            and strings(r.get("sessions"))
            for r in rejected
        )
    )


def remember(store: Path, file: Path) -> None:
    try:
        state = json.loads(file.read_text())
    except json.JSONDecodeError as err:
        sys.exit(f"{file}: {err}")
    if not valid(state):
        sys.exit(f"{file}: not a dream state, see SKILL.md")
    store.mkdir(parents=True, exist_ok=True)
    draft = store / f"{STATE}.new"
    draft.write_text(json.dumps(state, indent=1, ensure_ascii=False) + "\n")
    draft.replace(store / STATE)


def main() -> None:
    parser = argparse.ArgumentParser(
        description=__doc__,
        formatter_class=argparse.RawDescriptionHelpFormatter,
    )
    sub = parser.add_subparsers(dest="cmd", required=True)
    sub.add_parser("check").add_argument("store", type=Path)
    for name in ("stage", "apply"):
        p = sub.add_parser(name)
        p.add_argument("store", type=Path)
        p.add_argument("work", type=Path)
    p = sub.add_parser("remember")
    p.add_argument("store", type=Path)
    p.add_argument("file", type=Path)
    args = parser.parse_args()

    store = args.store.resolve()
    if args.cmd == "remember":
        remember(store, args.file)
        return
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
