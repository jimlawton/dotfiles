#!/usr/bin/env python3
"""Keep the PR lines in Jim's Obsidian daily note up to date.

add OWNER/REPO N [--section NAME]   list a PR under Activities (default New)
merged OWNER/REPO N                 mark a listed PR merged (✅)
closed OWNER/REPO N                 mark a listed PR closed unmerged (❌)
sync                                mark every listed PR GitHub shows done
carry                               copy the last note's open PRs in
show                                print the note's Activities section

Only the Activities section is touched. The note itself is created by Jim's
cron job; if today's is missing, nothing is written. The first add, merged,
closed or sync of a day also carries the last note's open PRs over, once.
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
STATE = Path.home() / ".local/state/obsidian-daily"
MERGED = "✅"
CLOSED = "❌"
LOOKBACK_DAYS = 14
HEADERS = {"New": "- New", "Ongoing": "- Ongoing", "Review": "- Review:"}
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


def done(line: str) -> bool:
    return MERGED in line or CLOSED in line


def mark(line: str, emoji: str) -> str:
    return line if done(line) else line.rstrip() + f" {emoji}"


def write(path: Path, lines: list[str]) -> None:
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=".daily-")
    with os.fdopen(fd, "w") as f:
        f.write("\n".join(lines))
    os.replace(tmp, path)


def is_group(line: str, section: str) -> bool:
    return line.rstrip().rstrip(":") == f"- {section}"


def insert_under(lines: list[str], section: str, entry: str) -> str:
    """Append entry to a group, making the group if it is missing.

    A new Ongoing group goes first, as yesterday's work leads the day; any
    other new group goes last.
    """
    start, end = activities_bounds(lines)
    head = next(
        (i for i in range(start + 1, end) if is_group(lines[i], section)),
        None,
    )
    header = HEADERS.get(section, f"- {section}")
    if head is None:
        if section == "Ongoing":
            lines[start + 1:start + 1] = [header, entry]
        else:
            at = end
            while at > start + 1 and not lines[at - 1].strip():
                at -= 1
            lines[at:at] = [header, entry]
        return f"under new '{header}'"
    at = head + 1
    while at < end and lines[at].startswith(("\t", "    ")):
        at += 1
    lines.insert(at, entry)
    return f"under '{header}'"


def label(url: str) -> str:
    """The PR's number, with its repository named, since titles repeat across repositories."""
    m = PR_URL.search(url + ")")
    repo, number = m.group(1), m.group(2)
    return f"{repo.split('/', 1)[1]}#{number}"


def entry_for(info: dict) -> str:
    entry = f"\t- {label(info['url'])}: "
    entry += f"[{info['title']}]({info['url']})"
    if info["state"] == "MERGED":
        entry += f" {MERGED}"
    elif info["state"] == "CLOSED":
        entry += f" {CLOSED}"
    return entry


def add(lines: list[str], repo: str, number: int, section: str) -> str:
    info = pr_info(repo, number)
    url = url_of(repo, number)
    for i, l in enumerate(lines):
        if url in l:
            emoji = {"MERGED": MERGED, "CLOSED": CLOSED}.get(info["state"])
            if emoji and not done(l):
                lines[i] = mark(l, emoji)
                return f"already listed; marked {emoji}: {number}"
            return f"already listed: {number}"
    where = insert_under(lines, section, entry_for(info))
    return f"added {where}: {number}"


def set_mark(lines: list[str], repo: str, number: int, emoji: str) -> str:
    url = url_of(repo, number)
    hits = [i for i, l in enumerate(lines) if url in l]
    if not hits:
        return f"not listed: {number}"
    for i in hits:
        lines[i] = mark(lines[i], emoji)
    return f"marked {emoji}: {number}"


def sync(lines: list[str]) -> list[str]:
    start, end = activities_bounds(lines)
    result = []
    for i in range(start, end):
        m = PR_URL.search(lines[i])
        if not m or done(lines[i]):
            continue
        repo, number = m.group(1), int(m.group(2))
        state = pr_info(repo, number)["state"]
        emoji = {"MERGED": MERGED, "CLOSED": CLOSED}.get(state)
        if emoji:
            lines[i] = mark(lines[i], emoji)
            result.append(f"marked {emoji}: {repo}#{number}")
    return result or ["nothing to mark"]


def previous_note(day: dt.date) -> Path | None:
    for back in range(1, LOOKBACK_DAYS + 1):
        path = note_path(day - dt.timedelta(days=back))
        if path.exists():
            return path
    return None


def carry(lines: list[str], day: dt.date) -> list[str]:
    """Copy the previous note's PRs that are still open into today's.

    A PR under a Review group stays under Review; any other goes under
    Ongoing. One already listed today, or merged or closed since, is left.
    """
    prev = previous_note(day)
    if prev is None:
        return [f"no note in the last {LOOKBACK_DAYS} days to carry from"]
    old = prev.read_text().split("\n")
    start, end = activities_bounds(old)
    today = "\n".join(lines)
    result = []
    group = ""
    for line in old[start + 1:end]:
        if line.startswith("- "):
            group = line[2:].rstrip().rstrip(":")
        m = PR_URL.search(line)
        if not m or done(line) or m.group(0) in today:
            continue
        repo, number = m.group(1), int(m.group(2))
        info = pr_info(repo, number)
        if info["state"] != "OPEN":
            continue
        section = "Review" if group.startswith("Review") else "Ongoing"
        where = insert_under(lines, section, entry_for(info))
        today = "\n".join(lines)
        result.append(f"carried {where}: {repo}#{number}")
    return result or [f"nothing open to carry from {prev.name}"]


def carried_marker(day: dt.date) -> Path:
    return STATE / f"carried-{day:%Y-%m-%d}"


def main() -> int:
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--date", type=dt.date.fromisoformat,
                   default=dt.date.today())
    sub = p.add_subparsers(dest="cmd", required=True)
    for name in ("add", "merged", "closed"):
        s = sub.add_parser(name)
        s.add_argument("repo")
        s.add_argument("number", type=int)
        if name == "add":
            s.add_argument("--section", default="New")
    sub.add_parser("sync")
    sub.add_parser("carry")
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

    result = []
    marker = carried_marker(args.date)
    if args.cmd == "carry" or not marker.exists():
        result += carry(lines, args.date)
        STATE.mkdir(parents=True, exist_ok=True)
        marker.touch()
    if args.cmd == "add":
        result.append(add(lines, args.repo, args.number, args.section))
    elif args.cmd == "merged":
        result.append(set_mark(lines, args.repo, args.number, MERGED))
    elif args.cmd == "closed":
        result.append(set_mark(lines, args.repo, args.number, CLOSED))
    elif args.cmd == "sync":
        result += sync(lines)
    if "\n".join(lines) != text:
        write(path, lines)
    print("\n".join(result))
    return 0


if __name__ == "__main__":
    sys.exit(main())
