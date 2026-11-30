---
name: obsidian-daily
description: Use when a PR Jim is working on or reviewing is opened, pushed, merged or closed, or when Jim asks to update or sync his Obsidian daily note - keeps the PR lines under Activities in today's note current
---

# Obsidian daily note

Jim tracks his day in `~/Obsidian/Notes/Daily Notes/YYYY/MM/Daily
YYYY-MM-DD.md`. A cron job creates each weekday's note at 08:00; never create
one. Only the `## Activities` section is ours to edit: leave Todo, Personal,
Agenda and Jim's free-text lines alone.

PR lines look like this, nested one tab under a group line:

```
- New
	- foobar#692: [feat(scripts): XYZA-3839 blah blah blah](https://github.com/jimlawton/foobar/pull/692)
```

A PR is labelled with its repository, as `textract#12:` in place of `12:`, since titles repeat across repositories.

A merged PR gets ` ✅` at the end of its line. The title is the PR's own,
read from GitHub, so it carries no customer names.

## When

- **A PR opens** (Jim's push block ran and the PR is checked on GitHub): add
  it under `- New`. A PR Jim is reviewing for someone else goes under
  `- Review:`.
- **A PR merges** (checked on GitHub): mark it merged. If it isn't listed
  today, add it (it lands with ✅ already).
- **Jim asks to sync**, or at the start of a session's first status report:
  run `sync`.
- A closed, unmerged PR: add a red X emoji at the end of the line.
- **Each morning**, PRs still open in the last note are carried over: under
  `- Ongoing` (made first in Activities if missing), or under `- Review:` for
  ones listed there. This happens on the day's first add, merged, closed or
  sync, once (a marker in `~/.local/state/obsidian-daily/`), so a carried
  line Jim deletes stays deleted. Merged or closed PRs are not carried.

## How

```bash
s=~/.claude/skills/obsidian-daily/scripts/daily_note.py
python3 $s add jimlawton/foobar 692          # under "- New"
python3 $s add jimlawton/foobar 654 --section "Review"
python3 $s merged jimlawton/foobar 692
python3 $s closed jimlawton/foobar 692                    # ❌, unmerged
python3 $s carry                                          # run the carry again
python3 $s sync                                           # ✅ / ❌ for each done
python3 $s show                                           # read Activities
```

Each command is idempotent: a PR already listed is not added twice, and ✅ or
❌ is not doubled. URLs are matched with the closing `)`, so #69 never matches
#692. Exit 3 means today's note doesn't exist yet (before 08:00, or a day the
cron skips): say so, and add the PR once the note exists.

Report what the script printed, not what you expected it to print.
