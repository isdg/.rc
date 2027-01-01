-- ============================================================
--          PALACE: the vault `plc config` names, and links into it
-- ============================================================
local M = {}

-- Resolved, since the vault may be reached via a symlink; a file not yet
-- written resolves through its directory.
local function real(path)
    local dir = vim.fs.dirname(path)
    return vim.uv.fs_realpath(path) or vim.fs.joinpath(
        vim.uv.fs_realpath(dir) or dir, vim.fs.basename(path))
end
M.real = real

local vault

--- The vault's real path, or nil when `plc` names none. Asked once.
function M.root()
    if vault == nil then
        local ok, out = pcall(function()
            return vim.system({ "plc", "config" }, { text = true }):wait()
        end)
        vault = ok and out.code == 0 and real(vim.trim(out.stdout)) or false
    end
    return vault or nil
end

--- The vault when buffer bufnr is a note inside it, else nil.
function M.owner(bufnr)
    local root, name = M.root(), vim.api.nvim_buf_get_name(bufnr)
    if root and name ~= "" and vim.fs.relpath(root, real(name)) then
        return root
    end
end

-- What an @ may follow, what ends a bare name, and what it can't end in:
-- plc's rule (plc-core/src/at.rs).
local OPENERS = [[^[%s(%[{<"'*|]$]]
local STOPS = [=[[%s%[%](){}<>"`|*,;\\]]=]
local QUOTES = { "“", "”", "«", "»", "„" }
local SPACES = { 0x85, 0xA0, 0x1680, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000 }

local function fits(name)
    for _, quote in ipairs(QUOTES) do
        if name:find(quote, 1, true) then return false end
    end
    -- Lua's %s knows ASCII only; plc ends a name at any Unicode space.
    for _, c in ipairs(vim.fn.str2list(name)) do
        if vim.list_contains(SPACES, c) or c >= 0x2000 and c <= 0x200A then
            return false
        end
    end
    -- Past ASCII a letter is told by its case: 日本 gets brackets, as 🎉 must.
    local first = vim.fn.strcharpart(name, 0, 1)
    local letter = first:find("^[%w_]") ~= nil
        or vim.fn.toupper(first) ~= vim.fn.tolower(first)
    return letter and not name:find(STOPS)
        and not name:find("[.:!?'/#^]$")
        and not (vim.endswith(name, "’") or vim.endswith(name, "…"))
end

-- Whether a code fence opened in lines, quoted or not, is open after them.
local function fenced(lines)
    local open
    for _, line in ipairs(lines) do
        local body = vim.trim((line:gsub("^[%s>]+", "")))
        local mark = body:match("^```+") or body:match("^~~~+")
        if open then
            if mark == body and vim.startswith(mark, open) then open = nil end
        elseif mark and not (mark:sub(1, 1) == "`"
                and body:find("`", #mark + 1, true)) then
            open = mark
        end
    end
    return open ~= nil
end

--- Links to the note paths, by basename as plc resolves it, to go between
--- the texts before and rest: `@name`, or `[[name]]` where that would not
--- read back as the name, as in code, where plc reads no @.
function M.links(paths, before, rest, in_fence)
    local code = in_fence or (before .. rest):find("`", 1, true) ~= nil
    local opens = before == "" or before:sub(-1):find(OPENERS) ~= nil
    local tail = rest:gsub("^[.:!?]+", "")
    local ends = tail == "" or tail:sub(1, 1):find(STOPS) ~= nil
    local out = {}
    for i, path in ipairs(paths) do
        local name = vim.fn.fnamemodify(path, ":t:r")
        local bare = not code and fits(name)
            and (i > 1 or opens) and (i < #paths or ends)
        out[i] = (bare and "@%s" or "[[%s]]"):format(name)
    end
    return out
end

-- plc's stdout, or nil when it failed; what it says on stderr is shown.
local function plc(args)
    local out = vim.system(vim.list_extend({ "plc" }, args), { text = true })
        :wait()
    local said = vim.trim(out.stderr)
    if said ~= "" then vim.notify(said, vim.log.levels.WARN) end
    return out.code == 0 and out.stdout or nil
end

--- Open the note `plc args...` prints, as the zsh wrappers (zsh/palace.zsh)
--- do. Returns whether it did.
function M.open(args)
    local path = plc(args)
    if not path then return false end
    vim.cmd.edit(vim.fn.fnameescape(vim.trim(path)))
    return true
end

--- Start typing a new paragraph below the current note's last line: past a
--- blank line, or on the last line when it is blank already.
function M.append()
    local last = vim.api.nvim_buf_line_count(0)
    if vim.api.nvim_buf_get_lines(0, -2, -1, true)[1]:find("%S") then
        vim.api.nvim_buf_set_lines(0, last, last, true, { "", "" })
        last = last + 2
    end
    vim.api.nvim_win_set_cursor(0, { last, 0 })
    vim.cmd.startinsert({ bang = true })
end

-- Pick one of the notes `plc <sub> -l` lists, in its order, previewed from
-- the dir `plc config` names for it, and open it.
local function pick(sub, open)
    local key = sub == "add" and "notes" or sub
    local list, dir = plc({ sub, "-l" }), plc({ "config", key })
    if not list or not dir then return end
    local names = {}
    for line in vim.gsplit(list, "\n", { trimempty = true }) do
        names[#names + 1] = (line:gsub("^%s*%*?%s*", ""))
    end
    require("fzf-lua").fzf_exec(names, {
        prompt = sub .. " > ",
        cwd = vim.trim(dir),
        previewer = "builtin",
        fzf_opts = { ["--no-sort"] = true },
        actions = {
            ["enter"] = function(selected)
                if selected[1] then open(selected[1], vim.trim(dir)) end
            end,
        },
    })
end

local function run(sub)
    return function(args) M.open(vim.list_extend({ sub }, args)) end
end

-- plc may leave a block in a note open here: its unsaved edits are written
-- first, or the buffer would go stale and saving it would drop the block.
local function save()
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        if vim.bo[buf].modified and M.owner(buf) then
            vim.api.nvim_buf_call(buf, function()
                vim.cmd("silent update")
            end)
        end
    end
end

local function dated(sub)
    return function(args)
        save()
        M.open(vim.list_extend({ sub }, args))
    end
end

-- A new shot is opened to be written in; one written (-i) or taken before
-- (--last) opens at the shot, as zsh's shot -o does.
local function shot(args)
    local new = not vim.iter(args):any(function(a)
        return a:find("^%-i") or a:find("^%-%-inline")
    end)
    save()
    if vim.list_contains(args, "--last") then
        local out = plc(vim.list_extend({ "shot", "--line" }, args))
        if not out then return end
        local line, path = vim.trim(out):match("^(%d+)\t(.*)$")
        vim.cmd.edit(vim.fn.fnameescape(path))
        vim.api.nvim_win_set_cursor(0, { tonumber(line), 0 })
    elseif M.open(vim.list_extend({ "shot" }, args)) then
        if new then
            M.append()
        else
            vim.cmd("normal! G")
        end
    end
end

local function weekly_shot(args)
    shot(vim.list_extend({ "-w" }, args))
end

-- -l picks a note to open and -L marks one, as the zsh wrappers do.
local function listed(sub, open, otherwise)
    return function(args)
        if args[1] == "-l" or args[1] == "--list" then
            pick(sub, open)
        elseif args[1] == "-L" or args[1] == "--mark" then
            plc(vim.list_extend({ sub }, args))
        else
            otherwise(args)
        end
    end
end

-- The path and line in a row of `plc recent -f tsv`.
local function place(row)
    local cols = vim.split(row, "\t", { plain = true })
    return cols[4], tonumber(cols[5])
end

local function row_previewer()
    local Row = require("fzf-lua.previewer.builtin").buffer_or_file:extend()
    function Row:new(...)
        Row.super.new(self, ...)
        return setmetatable(self, Row)
    end
    function Row:parse_entry(row)
        local path, line = place(row)
        return { path = path, line = line, col = 1 }
    end
    return Row
end

-- Pick among the notes changed and shots taken last, opened at the shot.
local function recent(args)
    local cmd = { "recent", "-f", "tsv" }
    local counted = vim.iter(args):any(function(arg)
        return vim.startswith(arg, "-n") or vim.startswith(arg, "--number")
    end)
    if not counted then vim.list_extend(cmd, { "-n", "100" }) end
    local out = plc(vim.list_extend(cmd, args))
    if not out or out == "" then return end
    require("fzf-lua").fzf_exec(vim.split(out, "\n", { trimempty = true }), {
        prompt = "recent > ",
        previewer = { _ctor = row_previewer },
        fzf_opts = {
            ["--no-sort"] = true,
            ["--no-hscroll"] = true,
            ["--delimiter"] = "\t",
            ["--with-nth"] = "{1}  {2}  {3}  {6}",
        },
        actions = {
            ["enter"] = function(selected)
                if not selected[1] then return end
                local path, line = place(selected[1])
                vim.cmd.edit(vim.fn.fnameescape(path))
                if line > 1 then
                    vim.api.nvim_win_set_cursor(0, { line, 0 })
                end
            end,
        },
    })
end

-- A picked note that plc has no name for, as in a day's dir.
local function open_path(name, dir)
    vim.cmd.edit(vim.fn.fnameescape(vim.fs.joinpath(dir, name)))
end

local function shots(kind, otherwise)
    return function(args)
        if args[1] == "-l" or args[1] == "--list" then
            recent({ "-k", kind, "-n", "10000" })
        else
            otherwise(args)
        end
    end
end

-- A note of a kind plc has, or of a file of yours enabled as a plugin.
local function kind(sub)
    return listed(sub, function(name) M.open({ sub, name }) end, run(sub))
end

-- zsh/palace.zsh's aliases.
local ALIASES = {
    dl = listed("daily", open_path, dated("daily")),
    wk = listed("weekly", open_path, dated("weekly")),
    ds = shots("ds", shot),
    ws = shots("ws", weekly_shot),
    nt = listed("add", open_path, run("add")),
    pt = run("top"),
    td = kind("todo"),
    mu = kind("murmur"),
    ig = kind("isg"),
    rr = recent,
}

M.aliases = vim.tbl_keys(ALIASES)
table.sort(M.aliases)

--- A command for each kind of note enabled in plc, by its name.
function M.kinds()
    local found, named = {}, { given = 1, week = 1, index = 1, one = 1 }
    local out = vim.fn.systemlist({ "plc", "plugin", "-f", "tsv" })
    for _, row in ipairs(vim.v.shell_error == 0 and out or {}) do
        local name, state, what = unpack(vim.split(row, "\t"))
        if state == "enabled" and named[what] then found[name] = kind(name) end
    end
    return found
end

--- :Plc ALIAS [ARGS]: the zsh alias ALIAS, with its args.
function M.command(args)
    local alias = ALIASES[args[1]] or M.kinds()[args[1]]
    if not alias then
        vim.notify(("Plc: %s is none of %s"):format(tostring(args[1]),
            table.concat(M.aliases, " ")), vim.log.levels.ERROR)
        return
    end
    alias(vim.list_slice(args, 2))
end

--- Pick vault notes in fzf, newest first, and put links to them at the
--- cursor: after it like p, or before it like P. Ctrl+A links the query
--- instead, through `plc add`: its note, made in the triage if new.
function M.link(after)
    local root = M.root()
    if not root then
        vim.notify("plc names no vault", vim.log.levels.WARN)
        return
    end
    local fzf = require("fzf-lua")
    local win = vim.api.nvim_get_current_win()
    local function put(paths)
        if #paths == 0 or not vim.api.nvim_win_is_valid(win) then return end
        vim.api.nvim_win_call(win, function()
            local line = vim.api.nvim_get_current_line()
            local row, at = unpack(vim.api.nvim_win_get_cursor(0))
            if after and line ~= "" then
                at = at + vim.str_utf_end(line, at + 1) + 1
            end
            local above = vim.api.nvim_buf_get_lines(0, 0, row - 1, true)
            local links = M.links(paths, line:sub(1, at), line:sub(at + 1),
                fenced(above))
            vim.api.nvim_put({ table.concat(links, " ") }, "c", after, true)
        end)
    end
    local name = after and "link" or "link before"
    fzf.files({
        cwd = root,
        prompt = name .. " > ",
        cmd = "rg --files --sortr modified -g '*.md'",
        file_icons = false,
        git_icons = false,
        -- Key help on the list's top border, as omni's tmux pickers wear it.
        fzf_opts = {
            ["--list-border"] = "top",
            ["--list-label-pos"] = "2",
            ["--list-label"] = (" %s · enter link · ctrl-a by name, new in"
                .. " triage "):format(name),
        },
        actions = {
            ["enter"] = function(selected, opts)
                put(vim.tbl_map(function(entry)
                    return fzf.path.entry_to_file(entry, opts).path
                end, selected))
            end,
            ["ctrl-a"] = {
                fn = function(_, opts)
                    local path = plc({ "add", opts.last_query or "" })
                    if path then put({ vim.trim(path) }) end
                end,
                header = false,
            },
        },
    })
end

return M
