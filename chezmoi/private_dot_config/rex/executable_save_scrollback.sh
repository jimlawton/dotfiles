#!/bin/sh
# Save every Rex pane's scrollback, for fish to replay after a server restart
# (see save_scrollback.lua and fish/conf.d/rex_process_tracker.fish).
# launchd runs this every minute: ~/Library/LaunchAgents/local.rex-scrollback.plist
set -u

rex=${REX:-rex}
here=$(dirname "$0")
base=${XDG_STATE_HOME:-$HOME/.local/state}/rex-scrollback

# The server's instance on the first line, then its sessions. No server, or
# one that isn't answering: nothing to save, and never start one.
list=$("$rex" --autostart=false do -e '
io.write(rex.call("server.status", {}).instance_id, "\n")
local res = rex.call("session.list", {})
for _, s in ipairs(res.sessions or res) do
    io.write(s.session_id, "\n")
end
' 2>/dev/null) || exit 0
inst=$(printf '%s\n' "$list" | head -n 1)
sessions=$(printf '%s\n' "$list" | tail -n +2)
[ -n "$inst" ] || exit 0

# A script reaches only the session it's started in.
for s in $sessions; do
    "$rex" --autostart=false do -s "$s" "$here/save_scrollback.lua" >/dev/null
done

# Sessions closed since their last snapshot.
for d in "$base/$inst"/*/; do
    [ -d "$d" ] || continue
    printf '%s\n' "$sessions" | grep -qx "session:$(basename "$d")" && continue
    rm -f -- "$d"*.vt "$d"*.tmp
    rmdir -- "$d" 2>/dev/null
done

# Snapshots from old servers whose panes never came back.
find "$base" -mindepth 3 -maxdepth 3 -name '*.vt' -mtime +7 -delete
find "$base" -mindepth 1 -type d -empty -delete
exit 0
