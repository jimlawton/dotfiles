-- Markdown panes for Rex: rendered like glow, but editable.
-- Started by `md` (fish/functions/md.fish) as NVIM_APPNAME=mdpane nvim, so
-- it shares nothing with any other vim or nvim setup.
--
--   Space         tick or untick the checkbox on this line, and save
--   double-click  the same, with the mouse
--   Cmd-C/X/V/A/Z copy, cut, paste, select all, undo (system clipboard)
--   > Jim: ...    an answer: saving a file in ~/nroc-scripts/out/ with a new
--                 one types it into the Rex pane labelled "supervisor"

vim.pack.add({ "https://github.com/MeanderingProgrammer/render-markdown.nvim" }, { confirm = false })

local o = vim.opt
o.termguicolors = true
o.mouse = "a"
o.number = false
o.signcolumn = "no"
o.wrap = true
o.linebreak = true
o.breakindent = true
o.conceallevel = 2
o.autoread = true
o.swapfile = false   -- the supervisor and Obsidian rewrite these files
o.undofile = true
o.clipboard = "unnamedplus"
o.laststatus = 3
o.cmdheight = 1

require("render-markdown").setup({
    file_types = { "markdown" },
    render_modes = { "n", "c", "t" },
    -- Show the raw markdown only on the line being edited.
    anti_conceal = { enabled = true },
    heading = { sign = false, width = "block", left_pad = 1, right_pad = 2 },
    code = { sign = false, width = "block", left_pad = 2, right_pad = 2 },
    pipe_table = { preset = "round" },
    checkbox = { checked = { scope_highlight = "@markup.strikethrough" } },
})

-- glow's nroc.json drew quote blocks in orange (256-colour 214); keep that,
-- and make answers stand out from the supervisor's quotes.
local function colours()
    vim.api.nvim_set_hl(0, "RenderMarkdownQuote", { fg = "#ffaf00" })
    vim.api.nvim_set_hl(0, "JimAnswer", { fg = "#5fd7ff", bold = true })
end
colours()
vim.api.nvim_create_autocmd("ColorScheme", { callback = colours })
vim.api.nvim_create_autocmd("BufWinEnter", {
    callback = function()
        if not vim.w.jim_match then
            vim.w.jim_match = vim.fn.matchadd("JimAnswer", [[^\s*> Jim:.*]])
        end
    end,
})

-- Pick up rewrites by the supervisor, Obsidian or the daily-note skill.
-- A buffer with unsaved edits gets Neovim's W12 question instead.
local timer = vim.uv.new_timer()
timer:start(1500, 1500, vim.schedule_wrap(function()
    if vim.fn.mode() ~= "c" and vim.fn.getcmdwintype() == "" then
        vim.cmd("silent! checktime")
    end
end))

-- Mac keys -------------------------------------------------------------------
-- Rex hands Cmd-keys to Neovim as <D-…>. Unmapped, Neovim drops the Cmd and
-- runs the bare key: Cmd-C on a mouse selection became `c` and deleted it.
local map = vim.keymap.set
map("x", "<D-c>", '"+y', { desc = "Copy" })
map("x", "<D-x>", '"+d', { desc = "Cut" })
map({ "n", "x" }, "<D-v>", '"+P', { desc = "Paste" })
map({ "i", "c" }, "<D-v>", "<C-r>+", { desc = "Paste" })
map({ "n", "x" }, "<D-a>", "ggVG", { desc = "Select all" })
map({ "n", "x" }, "<D-z>", "<Cmd>undo<CR>", { desc = "Undo" })
map("i", "<D-z>", "<C-o>u", { desc = "Undo" })
map({ "n", "o" }, "<D-c>", "<Nop>")
map({ "n", "o" }, "<D-x>", "<Nop>")

-- Checkboxes -----------------------------------------------------------------

local function toggle_checkbox()
    local line = vim.api.nvim_get_current_line()
    local new
    if line:match("^%s*[-*+] %[ %]") or line:match("^%s*%d+[.)] %[ %]") then
        new = line:gsub("%[ %]", "[x]", 1)
    elseif line:match("^%s*[-*+] %[[xX]%]") or line:match("^%s*%d+[.)] %[[xX]%]") then
        new = line:gsub("%[[xX]%]", "[ ]", 1)
    else
        return false
    end
    vim.api.nvim_set_current_line(new)
    if vim.bo.buftype == "" and not vim.bo.readonly and vim.fn.expand("%") ~= "" then
        vim.cmd("silent update")
    end
    return true
end

vim.api.nvim_create_autocmd("FileType", {
    pattern = "markdown",
    callback = function(ev)
        vim.keymap.set("n", "<Space>", toggle_checkbox,
            { buffer = ev.buf, desc = "Toggle checkbox and save" })
        vim.keymap.set("n", "<2-LeftMouse>", function()
            if not toggle_checkbox() then
                vim.cmd("normal! viw")
            end
        end, { buffer = ev.buf, desc = "Toggle checkbox and save" })
    end,
})

-- Answers to the supervisor ------------------------------------------------------

local OUT = vim.fn.expand("~/nroc-scripts/out/")

local function answers(buf)
    local set = {}
    for _, l in ipairs(vim.api.nvim_buf_get_lines(buf, 0, -1, false)) do
        local a = l:match("^%s*> Jim:%s*(.-)%s*$")
        if a and a ~= "" then
            set[a] = true
        end
    end
    return set
end

local function in_out(buf)
    return vim.api.nvim_buf_get_name(buf):sub(1, #OUT) == OUT
end

-- What the file held when it was read, so only answers added here are sent.
vim.api.nvim_create_autocmd({ "BufReadPost", "FileChangedShellPost" }, {
    callback = function(ev)
        if in_out(ev.buf) then
            vim.b[ev.buf].jim_sent = answers(ev.buf)
        end
    end,
})

-- MDPANE_SUPERVISOR names another pane label, for testing.
local SUPERVISOR = vim.env.MDPANE_SUPERVISOR or "supervisor"

local function supervisor_block(cb)
    vim.system({ "rex", "block", "ls", "--json" }, { text = true }, function(r)
        local ok, data = pcall(vim.json.decode, r.stdout or "")
        local found
        local function walk(t)
            if type(t) ~= "table" or found then
                return
            end
            if t.label == SUPERVISOR and t.block_id then
                found = t.block_id
                return
            end
            for _, v in pairs(t) do
                walk(v)
            end
        end
        if ok then
            walk(data)
        end
        cb(found)
    end)
end

local function notify(msg, level)
    vim.schedule(function()
        vim.notify(msg, level or vim.log.levels.INFO)
    end)
end

vim.api.nvim_create_autocmd("BufWritePost", {
    callback = function(ev)
        if not in_out(ev.buf) then
            return
        end
        local before = vim.b[ev.buf].jim_sent or {}
        local now = answers(ev.buf)
        vim.b[ev.buf].jim_sent = now
        local new = {}
        for a in pairs(now) do
            if not before[a] then
                new[#new + 1] = a
            end
        end
        if #new == 0 then
            return
        end
        table.sort(new)
        local file = vim.api.nvim_buf_get_name(ev.buf):gsub("^" .. vim.pesc(vim.env.HOME), "~")
        -- One line: a newline would send the message early.
        local msg = ("Jim answered in %s (lines starting \"> Jim:\"): %s. "
            .. "Apply each answer, then move it out of the open sections as usual.")
            :format(file, table.concat(new, " | ")):gsub("[\r\n]+", " ")
        supervisor_block(function(block)
            if not block then
                notify("No Rex pane labelled " .. SUPERVISOR .. ": answers saved, not sent", vim.log.levels.WARN)
                return
            end
            vim.system({ "rex", "send", "-b", block, msg }, {}, function(r)
                if r.code ~= 0 then
                    notify("rex send failed: " .. (r.stderr or ""), vim.log.levels.ERROR)
                    return
                end
                vim.system({ "rex", "send-key", "-b", block, "enter" }, {}, function()
                    notify(("Sent %d answer%s to the supervisor"):format(#new, #new == 1 and "" or "s"))
                end)
            end)
        end)
    end,
})
