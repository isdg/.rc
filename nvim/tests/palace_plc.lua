-- lua/palace.lua: :Plc and the palace layer's notes keys, on a throwaway
-- vault with fzf-lua stubbed. Needs plc:
--   nvim --clean --headless -l nvim/tests/palace_plc.lua
local nvim = vim.fs.dirname(vim.fs.dirname(vim.fs.abspath(arg[0])))
vim.opt.rtp:prepend(nvim)

local failed = 0
local function check(name, ok, detail)
    if not ok then failed = failed + 1 end
    io.stdout:write(("%s %s%s\n"):format(ok and "PASS" or "FAIL", name,
        ok and "" or ("  -- " .. vim.inspect(detail))))
end

vim.o.showmode = false
local notes, asked, picked = {}, 0, nil
vim.notify = function(msg) notes[#notes + 1] = msg end
vim.ui.input = function() asked = asked + 1 end
package.loaded["fzf-lua"] = {
    fzf_exec = function(names, opts)
        picked = { names = names, opts = opts }
    end,
}
local function name() return vim.api.nvim_buf_get_name(0) end
local function base() return vim.fs.basename(name()) end
local function same(a, b)
    return vim.uv.fs_realpath(a) == vim.uv.fs_realpath(b)
end
local function plc(...)
    return vim.trim(vim.fn.system(vim.list_extend({ "plc" }, { ... })))
end

local kinds = vim.env.PLC_KINDS_DIR or vim.env.HOME .. "/plc-isg/kinds"
local tmp = vim.fs.normalize(vim.fn.tempname())
local ok, err = pcall(function()
    vim.fn.mkdir(tmp .. "/vault/notes", "p")
    vim.env.HOME, vim.env.PALACE_DIR = tmp, tmp .. "/vault"
    vim.fn.mkdir(tmp .. "/.plc", "p")
    vim.fn.writefile({ "sign = isg" }, tmp .. "/.plc/.plcrc")
    -- Kinds of note that are in a plc before 0.2.0.
    for _, kind in ipairs(vim.fn.glob(kinds .. "/*.kind", true, true)) do
        vim.fn.system({ "plc", "plugin", "enable", kind })
    end
    local palace = require("palace")
    local Plc = palace.command

    Plc({ "dl" })
    check("dl: opens the note plc prints", same(name(), plc("daily")), name())
    vim.api.nvim_buf_set_lines(0, -1, -1, false, { "a", "b" })
    vim.cmd("silent write")
    vim.cmd.enew()
    Plc({ "dl" })
    check("dl: not at its last line", vim.fn.line(".") == 1, vim.fn.line("."))
    Plc({ "dl", "01", "02", "26" })
    check("dl: takes plc's args", base() == "2026-02-01.md", name())

    vim.cmd.enew()
    Plc({ "ds" })
    local lines = vim.api.nvim_buf_get_lines(0, 0, -1, true)
    check("ds: a block in the daily note, the cursor past a blank line",
        same(name(), plc("daily")) and lines[#lines - 2]:find("^isg %d")
            and lines[#lines - 1] == "" and lines[#lines] == ""
            and vim.fn.line(".") == #lines, lines)
    -- The first key runs in normal mode, before startinsert takes hold.
    vim.api.nvim_feedkeys("\27typed", "xt", false)
    check("ds: typing", vim.fn.getline("$") == "typed", vim.fn.getline(1, "$"))
    vim.cmd.enew()
    Plc({ "ds", "-H", "-x", "h" })
    check("ds -H: typing on its one blank line", vim.deep_equal(
        vim.api.nvim_buf_get_lines(0, 0, -1, true), { "" }), name())
    for _, args in ipairs({ { "-i", "body", "-x", "i" }, { "--last" } }) do
        vim.cmd("silent update | %bwipeout")
        Plc(vim.list_extend({ "ds" }, args))
        check("ds " .. args[1] .. ": just opens", vim.deep_equal(
            vim.api.nvim_buf_get_lines(0, 0, -1, true),
            vim.fn.readfile(name())), name())
        local at = args[1] == "-i" and "body" or "i 20"
        check("ds " .. args[1] .. ": at the shot",
            vim.startswith(vim.fn.getline("."), at), vim.fn.getline("."))
    end
    Plc({ "dl" })
    vim.api.nvim_buf_set_lines(0, -1, -1, false, { "unsaved" })
    Plc({ "ds", "-i", "block" })
    local text = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, true), "|")
    check("ds: keeps the unsaved edits of the note, above the block",
        text:find("|typed|.*|unsaved||isg [^|]*||block$"), text)
    vim.api.nvim_buf_set_lines(0, -1, -1, false, { "hidden" })
    vim.cmd("hide enew")
    Plc({ "dl", "-x", "call" })
    text = table.concat(vim.api.nvim_buf_get_lines(0, 0, -1, true), "|")
    check("dl -x: the same from another buffer",
        text:find("|block|hidden||call [^|]*||$"), text)
    vim.cmd.enew()
    Plc({ "ws", "-x", "w" })
    check("ws: a block in the weekly note, typing",
        same(name(), plc("weekly")) and vim.fn.getline("$") == ""
            and vim.fn.line(".") > 1, name())

    vim.cmd.enew()
    Plc({ "ig" })
    check("a plc error is shown, nothing opened",
        name() == "" and (notes[#notes] or ""):find("no isg notes"), notes)
    Plc({ "xx" })
    check("an unknown alias says so",
        (notes[#notes] or ""):find(
            "xx is none of dl ds ig mu nt pt rr td wk ws"),
        notes)

    local refusals = { nt = "<NAME>", mu = "a note name is required" }
    for alias, says in pairs(refusals) do
        vim.cmd.enew()
        Plc({ alias })
        check(alias .. ": no name is plc's error, asks nothing, opens nothing",
            asked == 0 and name() == ""
                and (notes[#notes] or ""):find(says, 1, true), notes)
    end
    Plc({ "nt", "given" })
    check("nt NAME: opens it", base() == "given.md", name())

    local said = #notes
    Plc({ "nt", "given", "-t", "late" })
    check("nt -t: opens a note there already, and shows what plc says",
        base() == "given.md" and #notes == said + 1
            and notes[#notes]:find("@late not added", 1, true), notes)

    Plc({ "nt", "--last" })
    check("nt --last: opens the last note", base() == "given.md", name())

    local day = plc("config", "daily")
    vim.fn.mkdir(day .. "/2020/03", "p")
    vim.fn.writefile({ "old" }, day .. "/2020/03/2020-03-05.md")
    vim.fn.writefile({ "old" }, plc("config", "weekly") .. "/2020-W10.md")
    for alias, pick in pairs({
        dl = "2020/03/2020-03-05.md", wk = "2020-W10.md", nt = "given.md",
    }) do
        Plc({ alias, "-l" })
        check(alias .. " -l: lists its notes",
            vim.tbl_contains(picked.names, pick), picked.names)
        vim.cmd.enew()
        picked.opts.actions.enter({ pick })
        check(alias .. " -l: opens the pick",
            same(name(), picked.opts.cwd .. "/" .. pick), name())
    end
    plc("shot", "-i", "of the day")
    plc("shot", "-w", "-i", "of the week")
    for alias, text in pairs({ ds = "of the day", ws = "of the week" }) do
        Plc({ alias, "-l" })
        check(alias .. " -l: lists only its shots",
            vim.iter(picked.names):any(function(r)
                return vim.endswith(r, "\t" .. text)
            end) and vim.iter(picked.names):all(function(r)
                return r:find("\t" .. alias .. "\t", 1, true) ~= nil
            end), picked.names)
    end

    Plc({ "mu", "first" })
    check("mu NAME: a new murmur note", base() == "first.md", name())
    Plc({ "mu", "-l" })
    check("mu -l: lists murmur notes, previewed from their dir",
        vim.tbl_contains(picked.names, "first.md") and same(picked.opts.cwd,
            vim.fs.dirname(name())), picked)
    vim.cmd.enew()
    picked.opts.actions.enter({ "first.md" })
    check("mu -l: opens the pick", base() == "first.md", name())

    local old = plc("todo", "-n")
    local new = plc("todo", "-n", "-x", "b")
    Plc({ "td", "-l" })
    check("td -l: names without the last note's star", vim.deep_equal(
        vim.fn.sort(vim.deepcopy(picked.names)),
        vim.fn.sort({ vim.fs.basename(old), vim.fs.basename(new) })),
        picked.names)
    check("td -l: previewed from plc config todo",
        same(picked.opts.cwd, vim.fs.dirname(old)), picked.opts.cwd)
    picked.opts.actions.enter({ vim.fs.basename(old) })
    check("td -l: opens the pick", same(name(), old), name())
    check("td -l: and marks it last", same(plc("todo"), old), plc("todo"))
    picked.opts.actions.enter({})
    check("td -l: nothing picked, nothing opened", same(name(), old), name())

    plc("isg", "-n")
    plc("isg", "-n")
    Plc({ "ig", "-L", "isg0" })
    check("ig -L: marks without opening",
        base() ~= "isg0.md" and vim.fs.basename(plc("isg")) == "isg0.md",
        name())
    Plc({ "ig", "-l" })
    picked.opts.actions.enter({ "isg1.md" })
    check("ig -l: opens the pick", base() == "isg1.md", name())

    plc("shot", "-i", "find me")
    Plc({ "rr" })
    local row = vim.iter(picked.names):find(function(r)
        return r:find("\tds\t.*\tfind me$")
    end)
    check("rr: lists a shot with its text", row ~= nil, picked.names)
    vim.cmd.enew()
    picked.opts.actions.enter({ row })
    check("rr: opens the pick at the shot", same(name(), plc("daily"))
        and vim.fn.getline("."):find("^isg %d")
        and vim.fn.getline(vim.fn.line(".") + 2) == "find me",
        vim.fn.getline("."))
    Plc({ "rr", "-n", "1" })
    check("rr -n: as many as asked", #picked.names == 1, picked.names)
    for i = 1, 12 do plc("add", "many " .. i, "-x", "many") end
    Plc({ "rr", "-x", "many" })
    check("rr -x: over plc's own 10", #picked.names == 12, picked.names)
    Plc({ "rr", "-x", "many", "--number=2" })
    check("rr -x: takes a number too", #picked.names == 2, picked.names)

    vim.fn.writefile({ "names = index", "dir = notes/cooking", "code = re" },
        tmp .. "/recipe.kind")
    plc("plugin", "enable", tmp .. "/recipe.kind")
    Plc({ "recipe", "-n" })
    check("a kind by its name: makes a note", base() == "recipe0.md", name())
    Plc({ "recipe", "-l" })
    check("a kind by its name: -l picks", picked ~= nil, picked)

end)
if not ok then
    failed = failed + 1
    io.stdout:write("FAIL error: " .. tostring(err) .. "\n")
end
vim.fn.delete(tmp, "rf")
io.stdout:write(failed == 0 and "ok\n" or ("%d failed\n"):format(failed))
os.exit(failed == 0 and 0 or 1)
