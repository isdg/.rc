-- ============================================================
--  PLUGINS LAYER: palace/plc notes, stamps, links, graph; hr, lean, dap
-- ============================================================
-- <leader><leader> opens a layer whose bare letters are tools, each handing off
-- to a sub-layer of that tool's verbs — the shape of tmux's `plugins` table
-- (C-Enter C-Enter, then a letter, then the verb), down to the name.
--
-- This replaces <leader>P* and <leader>H*, which spent two shifted top-level
-- prefixes on four keys between them. The stamps are pts / ptS, t being
-- todo's prefix as in zsh; hr's toggle and locate are hh / hl, leaving r, u
-- and f to the panel's verbs and R and F to its views.
local map = require("keymaps.leader").map
local layer = require("keymaps.layer")

local function stamp(fmt)
    return function() vim.api.nvim_put({ os.date(fmt) }, "c", true, true) end
end

-- hr.vim (lua/plugins/misc.lua). Locate reveals the current article's row,
-- opening/refreshing the panel and showing read articles under unread-only.
-- r, u and f act on the article being read, as on the panel's row: read,
-- unread, favorite (a toggle). R and F switch the panel to its recent or
-- favorites view from anywhere, landing on the article being read (again:
-- back to the list). Bookmarks are reading places kept by `hr bookmark`:
-- b opens their verbs, the list being the panel's bookmarks view, newest
-- first; B opens the newest.
local function act(verb, done)
    return function()
        local path = vim.api.nvim_buf_get_name(0)
        local hr = vim.g.hr_binary or "hr"
        vim.system({ hr, verb, path }, { text = true }, vim.schedule_wrap(
            function(r)
                if r.code ~= 0 then
                    vim.notify("hr: " .. vim.trim(r.stderr),
                        vim.log.levels.ERROR)
                    return
                end
                vim.notify(("hr: %s %s"):format(done,
                    vim.fn.fnamemodify(path, ":t")))
                if vim.fn.bufwinid("hr://reading-list") ~= -1 then
                    vim.cmd.HrRefresh()
                end
            end))
    end
end

local BOOKMARKS = {
    c = { desc = "create", run = "HrBookmark" },
    l = { desc = "list", run = "HrView bookmarks" },
    x = { desc = "delete", run = "HrBookmark!" },
}

-- Marks take the visual selection, which <leader><leader> in visual mode
-- leaves to set '< and '>. From normal mode those marks hold a stale
-- selection, so c and n refuse rather than mark it.
local selected = false

local function corrupt(ask)
    return function()
        if not selected then
            vim.notify("hr: select the corrupted text first",
                vim.log.levels.WARN)
            return
        end
        local note = ask and vim.fn.input("corruption note: ") or ""
        vim.cmd.HrCorrupt({ args = note ~= "" and { note } or {} })
    end
end

local CORRUPT = {
    c = { desc = "mark", run = corrupt(false) },
    n = { desc = "mark with note", run = corrupt(true) },
    u = { desc = "undo", run = "HrCorruptUndo" },
}

local HR = {
    h = { desc = "toggle", run = "HrToggle" },
    l = { desc = "locate", run = "HrLocate" },
    r = { desc = "read", run = act("read", "read") },
    u = { desc = "unread", run = act("unread", "unread") },
    f = { desc = "favorite", run = act("fav", "toggled favorite on") },
    R = { desc = "recent", run = "HrView recent" },
    F = { desc = "favorites", run = "HrView --fav" },
    b = { desc = "bookmarks", name = "BOOKMARKS", keys = BOOKMARKS },
    B = { desc = "resume", run = "HrResume" },
    c = { desc = "corrupt", name = "CORRUPT", keys = CORRUPT },
}

-- :Plc ALIAS [ARGS] runs zsh/palace.zsh's aliases, flags and all: :Plc mm -l.
vim.api.nvim_create_user_command("Plc",
    function(o) require("palace").command(o.fargs) end, {
        nargs = "+",
        desc = "palace: a zsh/palace.zsh alias",
        complete = function(lead, line)
            if #vim.split(line, "%s+") > 2 then return {} end
            return vim.tbl_filter(function(alias)
                return vim.startswith(alias, lead)
            end, require("palace").aliases)
        end,
    })

local function plc(alias)
    return function() require("palace").command({ alias }) end
end

-- The notes keys are :Plc's aliases with no arguments; ts and tS give way to
-- td, being t and T before it.
local PALACE = {
    dl = { desc = "daily", run = plc("dl") },
    wk = { desc = "weekly", run = plc("wk") },
    sd = { desc = "shot", run = plc("sd") },
    sw = { desc = "weekly shot", run = plc("sw") },
    nt = { desc = "note", run = plc("nt") },
    pt = { desc = "top", run = plc("pt") },
    td = { desc = "todo", run = plc("td") },
    mm = { desc = "murmur", run = plc("mm") },
    ig = { desc = "isg", run = plc("ig") },
    rr = { desc = "recent", run = plc("rr") },
    -- The same clock as tS without the isg prefix; its desc in the old
    -- <leader>PT said UTC, which the format string never was.
    ts = { desc = "stamp bare", run = stamp("%Y-%m-%d %H:%M:%S %z") },
    -- format: isg 2026-06-04 13:15:42 +0200  (local time + local UTC offset)
    tS = { desc = "stamp", run = stamp("isg %Y-%m-%d %H:%M:%S %z") },
    -- [[links]] to notes picked in fzf (lua/palace.lua), put like p and P.
    a = { desc = "link", run = function() require("palace").link(true) end },
    A = {
        desc = "link before",
        run = function() require("palace").link(false) end,
    },
    -- The vault as `git log --graph`, in its own tab (lua/palace_graph.lua).
    g = { desc = "graph", run = function() require("palace_graph").open() end },
}

-- lean.nvim (lua/plugins/lsp.lua). Its commands exist once a .lean buffer
-- has loaded it, so the verbs error harmlessly anywhere else.
local LEAN = {
    i = { desc = "infoview", run = "LeanInfoviewToggle" },
    g = { desc = "go to infoview", run = "LeanGotoInfoview" },
    a = { desc = "accept suggestion", run = "LeanInfoviewAcceptSuggestion" },
    s = { desc = "fill sorry", run = "LeanSorryFill" },
    r = { desc = "restart file", run = "LeanRestartFile" },
    R = { desc = "refresh deps", run = "LeanRefreshFileDependencies" },
    ["\\"] = { desc = "how to type", run = "LeanAbbreviationsReverseLookup" },
}

-- nvim-dap (lua/plugins/debug.lua), verbs named as in gdb. Motion verbs stay,
-- so the layer doubles as a stepping mode until Esc; b leaves it, since
-- placing a breakpoint means moving the cursor first.
local function dap(verb)
    return function() require("dap")[verb]() end
end

-- dap-view's commands exist once nvim-dap has pulled it in.
local function view(cmd)
    return function()
        require("dap")
        vim.cmd(cmd)
    end
end

local function condition()
    vim.ui.input({ prompt = "Condition: " }, function(expr)
        if expr and expr ~= "" then require("dap").set_breakpoint(expr) end
    end)
end

-- Starting a session opens the configuration picker, which needs the keys
-- the layer would take; only continuing a running session stays.
local function in_session() return require("dap").session() ~= nil end

local DEBUG = {
    b = { desc = "break", run = dap("toggle_breakpoint") },
    B = { desc = "if", run = condition },
    c = { desc = "cont", run = dap("continue"), stay = in_session },
    C = { desc = "here", run = dap("run_to_cursor"), stay = true },
    n = { desc = "next", run = dap("step_over"), stay = true },
    s = { desc = "step", run = dap("step_into"), stay = true },
    f = { desc = "finish", run = dap("step_out"), stay = true },
    w = { desc = "watch", run = view("DapViewWatch") },
    v = { desc = "view", run = view("DapViewToggle") },
    r = {
        desc = "repl",
        run = function() require("dap").repl.toggle() end,
    },
    t = {
        desc = "test",
        run = function()
            require("dap")
            require("dap-python").test_method()
        end,
    },
    q = { desc = "quit", run = dap("terminate") },
}

local PLUGINS = {
    d = { desc = "debug", name = "DEBUG", keys = DEBUG },
    h = { desc = "hr reading list", name = "HR", keys = HR },
    l = { desc = "lean", name = "LEAN", keys = LEAN },
    p = { desc = "palace/plc", name = "PALACE", keys = PALACE },
}

map("n", "<leader><leader>", function() layer.open("PLUGINS", PLUGINS) end,
    { desc = "Plugins layer" })
map("x", "<leader><leader>", function()
    vim.cmd("normal! \27")
    selected = true
    layer.open("PLUGINS", PLUGINS)
    selected = false
end, { desc = "Plugins layer, on the selection" })
