#!/usr/bin/env python3
"""Keep the PR lines in Jim's Obsidian daily note up to date.

add OWNER/REPO N [--section NAME]   list a PR under Activities (default New)
merged OWNER/REPO N                 mark a listed PR merged (✅)
sync                                mark every listed PR GitHub shows merged
show                                print the note's Activities section

Only the Activities section is touched. The note itself is created by Jim's
cron job; if today's is missing, nothing is written.
"""
from __future__ import annotations

import argparse
import datetime as dt
import json
import os
import re
import subprocess
import sys
import tempfile
from pathlib import Path

VAULT = Path.home() / "Obsidian/Notes/Daily Notes"
MERGED = "✅"
PR_URL = re.compile(r"https://github\.com/([\w.-]+/[\w.-]+)/pull/(\d+)\)")


def note_path(day: dt.date) -> Path:
    return VAULT / f"{day:%Y}" / f"{day:%m}" / f"Daily {day:%Y-%m-%d}.md"


def pr_info(repo: str, number: int) -> dict:
    out = subprocess.run(
        ["gh", "pr", "view", str(number), "-R", repo,
         "--json", "title,url,state"],
        check=True, capture_output=True, text=True,
    ).stdout
    return json.loads(out)


def activities_bounds(lines: list[str]) -> tuple[int, int]:
    start = next(
        (i for i, l in enumerate(lines) if l.strip() == "## Activities"), None
    )
    if start is None:
        sys.exit("no '## Activities' heading in the note")
    end = next(
        (i for i in range(start + 1, len(lines))
         if lines[i].startswith("## ")),
        len(lines),
    )
    return start, end


def url_of(repo: str, number: int) -> str:
    return f"https://github.com/{repo}/pull/{number})"


def mark(line: str) -> str:
    return line if MERGED in line else line.rstrip() + f" {MERGED}"


def write(path: Path, lines: list[str]) -> None:
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=".daily-")
    with os.fdopen(fd, "w") as f:
        f.write("\n".join(lines))
    os.replace(tmp, path)


def add(lines: list[str], repo: str, number: int, section: str) -> str:
    info = pr_info(repo, number)
    url = url_of(repo, number)
    for i, l in enumerate(lines):
        if url in l:
            if info["state"] == "MERGED" and MERGED not in l:
                lines[i] = mark(l)
                return f"already listed; marked merged: {number}"
            return f"already listed: {number}"
    entry = f"\t- {number}: [{info['title']}]({info['url']})"
    if info["state"] == "MERGED":
        entry += f" {MERGED}"
    start, end = activities_bounds(lines)
    head = next(
        (i for i in range(start + 1, end)
         if lines[i].rstrip().rstrip(":") == f"- {section}"),
        None,
    )
    if head is None:
        at = end
        while at > start + 1 and not lines[at - 1].strip():
            at -= 1
        lines[at:at] = [f"- {section}", entry]
        return f"added under new '- {section}': {number}"
    at = head + 1
    while at < end and lines[at].startswith(("\t", "    ")):
        at += 1
    lines.insert(at, entry)
    return f"added under '- {section}': {number}"


def merged(lines: list[str], repo: str, number: int) -> str:
    url = url_of(repo, number)
    hits = [i for i, l in enumerate(lines) if url in l]
    if not hits:
        return f"not listed: {number}"
    for i in hits:
        lines[i] = mark(lines[i])
    return f"marked merged: {number}"


def sync(lines: list[str]) -> list[str]:
    start, end = activities_bounds(lines)
    done = []
    for i in range(start, end):
        m = PR_URL.search(lines[i])
        if not m or MERGED in lines[i]:
            continue
        repo, number = m.group(1), int(m.group(2))
        if pr_info(repo, number)["state"] == "MERGED":
            lines[i] = mark(lines[i])
            done.append(f"marked merged: {repo}#{number}")
    return done or ["nothing to mark"]


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--date", type=dt.date.fromisoformat,
                   default=dt.date.today())
    sub = p.add_subparsers(dest="cmd", required=True)
    a = sub.add_parser("add")
    a.add_argument("repo")
    a.add_argument("number", type=int)
    a.add_argument("--section", default="New")
    m = sub.add_parser("merged")
    m.add_argument("repo")
    m.add_argument("number", type=int)
    sub.add_parser("sync")
    sub.add_parser("show")
    args = p.parse_args()

    path = note_path(args.date)
    if not path.exists():
        print(f"no daily note yet: {path}", file=sys.stderr)
        return 3
    text = path.read_text()
    lines = text.split("\n")
    if args.cmd == "show":
        start, end = activities_bounds(lines)
        print("\n".join(lines[start:end]))
        return 0
    if args.cmd == "add":
        result = [add(lines, args.repo, args.number, args.section)]
    elif args.cmd == "merged":
        result = [merged(lines, args.repo, args.number)]
    else:
        result = sync(lines)
    if "\n".join(lines) != text:
        write(path, lines)
    print("\n".join(result))
    return 0


if __name__ == "__main__":
    sys.exit(main())
