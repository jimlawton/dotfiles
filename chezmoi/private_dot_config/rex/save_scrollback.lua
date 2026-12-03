-- Save each terminal pane's scrollback, so that the shell Rex restores in
-- the pane after a server restart can print it again. The replay side is in
-- fish/conf.d/rex_process_tracker.fish.
--
-- save_scrollback.sh runs this every minute, once per session, because a
-- script reaches only the session it's started in:
--   rex --autostart=false do -s SESSION ~/.config/rex/save_scrollback.lua
-- (init.lua can't: the server runs no timers from its config.)
--
-- Snapshots go to
-- $XDG_STATE_HOME/rex-scrollback/<server instance>/<session>/<block>.vt,
-- written as VT escape sequences so colors survive. A restarted server has a
-- new instance id, so every file under another instance's folder is waiting
-- to be replayed: fish claims it, and until it has, this leaves that pane
-- alone rather than overwrite its history with an empty screen.

local TERM = "com.superlogical.terminal"
local HOME = os.getenv("HOME")
local BASE = (os.getenv("XDG_STATE_HOME") or (HOME .. "/.local/state")) .. "/rex-scrollback"
local CHUNK = 983040        -- the most one format or blob_read reply carries
local KEEP_BYTES = 1048576  -- keep at most the last 1 MiB of each pane

local function warn(msg)
    io.stderr:write(os.date("%Y-%m-%d %H:%M:%S ") .. msg .. "\n")
end

local function lines(s)
    return (s or ""):gmatch("[^\n]+")
end

local function read_file(path)
    local f = io.open(path, "rb")
    if not f then
        return nil
    end
    local s = f:read("*a")
    f:close()
    return s
end

local function write_file(path, data)
    local tmp = path .. ".tmp"
    local f = assert(io.open(tmp, "wb"))
    f:write(data)
    f:close()
    assert(os.rename(tmp, path))
end

-- The pane's screen and scrollback as VT, cut to the last KEEP_BYTES.
local function capture(block_id)
    local r = rex.block.call(TERM, "format", {
        block_id = block_id, format = "vt", max_bytes = CHUNK,
    })
    local s
    if r.id == nil then
        s = r.content
    else
        local off = math.max(0, (r.total or 0) - KEEP_BYTES)
        local parts = {}
        while true do
            local b = rex.block.call(TERM, "blob_read", {
                block_id = block_id, id = r.id, offset = off, max_bytes = CHUNK,
            })
            local data = b.data or ""
            parts[#parts + 1] = data
            off = off + #data
            if b.eof or data == "" then
                break
            end
        end
        s = table.concat(parts)
        -- The cut can fall inside a line or an escape sequence: start at the
        -- next whole line, with styles reset.
        local nl = s:find("\n", 1, true)
        if nl then
            s = s:sub(nl + 1)
        end
        s = "\27[0m" .. s
    end
    -- End on a fresh line, so the restored shell's prompt doesn't land after
    -- the old one.
    if s:sub(-1) ~= "\n" then
        s = s .. "\r\n"
    end
    return s
end

local function terminal_blocks()
    local out = {}
    local res = assert(rex.call("session.list_blocks", { session_id = rex.session_id }))
    for _, b in ipairs(res.blocks or {}) do
        if b.creator_name == TERM then
            out[#out + 1] = b.block_id
        end
    end
    return out
end

assert(rex.session_id, "run with rex do -s SESSION")
local instance_dir = BASE .. "/" .. rex.call("server.status", {}).instance_id
local session_dir = instance_dir .. "/" .. rex.session_id:gsub("^session:", "")
-- Scrollback can hold secrets: keep it readable by this account only.
rex.exec({ "mkdir", "-p", "-m", "700", BASE, instance_dir, session_dir })

-- Blocks with a snapshot from an earlier server that no shell has claimed.
local waiting = {}
local found = rex.exec({ "find", BASE, "-mindepth", "3", "-maxdepth", "3",
    "-name", "*.vt", "-not", "-path", instance_dir .. "/*" })
for p in lines(found.stdout) do
    waiting[p:match("([^/]+)%.vt$")] = true
end

local live, saved = {}, 0
for _, block_id in ipairs(terminal_blocks()) do
    local id = block_id:gsub("^block:", "")
    live[id] = true
    if not waiting[id] then
        local ok, err = pcall(function()
            -- A full-screen program shows only its own screen; keep the
            -- snapshot taken before it started. Restarting it is the process
            -- tracker's job.
            local m = rex.block.call(TERM, "modes", { block_id = block_id })
            if m.screen == "alternate" then
                return
            end
            local path = session_dir .. "/" .. id .. ".vt"
            local content = capture(block_id)
            if content ~= read_file(path) then
                write_file(path, content)
                saved = saved + 1
            end
        end)
        if not ok then
            warn(block_id .. ": " .. tostring(err))
        end
    end
end

-- Panes closed, or moved to another session, since their last snapshot.
-- Closed sessions and old servers are save_scrollback.sh's to clean up.
local mine = rex.exec({ "find", session_dir, "-name", "*.vt" })
for p in lines(mine.stdout) do
    local id = p:match("([^/]+)%.vt$")
    if id and not live[id] then
        os.remove(p)
    end
end

return { saved = saved }
