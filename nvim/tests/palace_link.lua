-- lua/palace.lua: the vault lookup and <leader><leader>p a / A, Ctrl+A
-- included, with fzf-lua's picker stubbed. Needs plc, rg and the installed
-- fzf-lua:
--   nvim --clean --headless -l nvim/tests/palace_link.lua
local nvim = vim.fs.dirname(vim.fs.dirname(vim.fs.abspath(arg[0])))
vim.opt.rtp:prepend(nvim)
vim.opt.rtp:prepend(vim.fn.stdpath("data") .. "/lazy/fzf-lua")
local fzf = require("fzf-lua")

local failed = 0
local function check(name, ok, detail)
    if not ok then failed = failed + 1 end
    io.stdout:write(("%s %s%s\n"):format(ok and "PASS" or "FAIL", name,
        ok and "" or ("  -- " .. vim.inspect(detail))))
end
local function line() return vim.api.nvim_get_current_line() end

local picked, notes
fzf.files = function(opts) picked = opts end
vim.notify = function(msg) notes[#notes + 1] = msg end
local function fresh()
    package.loaded.palace = nil
    picked, notes = nil, {}
    return require("palace")
end

local tmp = vim.fs.normalize(vim.fn.tempname())
local vault = tmp .. "/vault"
local function write(rel, text, mtime)
    local path = vault .. "/" .. rel
    vim.fn.mkdir(vim.fs.dirname(path), "p")
    vim.fn.writefile({ text }, path)
    vim.uv.fs_utime(path, mtime, mtime)
    return path
end

local ok, err = pcall(function()
    vim.env.HOME, vim.env.PALACE_DIR = tmp, ""
    local palace = fresh()
    vim.api.nvim_set_current_line("x")
    palace.link(true)
    check("no vault: says so, opens no picker",
        picked == nil and notes[1] == "plc names no vault", notes)

    write("notes/old.md", "", 1000)
    write("notes/me/дар.md", "", 3000)
    write("notes/two words.md", "", 2000)
    write(".git/hidden.md", "", 4000)
    write("notes/skip.txt", "", 5000)
    vim.uv.fs_symlink(vault, tmp .. "/link")
    vim.env.PALACE_DIR = tmp .. "/link"
    palace = fresh()
    check("root: the vault's real path",
        palace.root() == vim.uv.fs_realpath(vault), palace.root())

    vim.cmd.edit(vault .. "/notes/old.md")
    check("owner: a note inside the vault", palace.owner(0) ~= nil)
    vim.cmd.edit(tmp .. "/link/notes/unwritten.md")
    check("owner: an unwritten note reached through the symlink",
        palace.owner(0) ~= nil, vim.api.nvim_buf_get_name(0))
    vim.cmd.edit(tmp .. "/outside.md")
    check("owner: nothing outside the vault", palace.owner(0) == nil)
    vim.cmd.enew()
    check("owner: nothing for an unnamed buffer", palace.owner(0) == nil)

    vim.api.nvim_set_current_line("ab")
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    palace.link(true)
    check("a: the picker runs in the vault",
        picked and picked.cwd == palace.root(), picked)
    local out = vim.system({ "sh", "-c", picked.cmd },
        { cwd = picked.cwd, text = true }):wait()
    local listed = vim.split(vim.trim(out.stdout), "\n")
    check("the list: notes only, newest first, hidden dirs skipped",
        vim.deep_equal(listed, {
            "notes/me/дар.md", "notes/two words.md", "notes/old.md",
        }), listed)

    picked.actions.enter({ listed[1] }, picked)
    check("a: puts the link after the cursor", line() == "a[[дар]]b", line())
    check("a: the cursor ends just past the link, as gp leaves it",
        vim.api.nvim_win_get_cursor(0)[2] == #"a[[дар]]")

    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    palace.link(false)
    picked.actions.enter({ listed[2], listed[3] }, picked)
    check("A: several picks go before the cursor, space-separated",
        line() == "[[two words]] [[old]]a[[дар]]b", line())

    local function put(text, col, after, entries)
        vim.api.nvim_set_current_line(text)
        vim.api.nvim_win_set_cursor(0, { 1, col })
        palace.link(after)
        picked.actions.enter(entries, picked)
        return line()
    end
    for _, case in ipairs({
        { "", 0, true, { listed[1] }, "@дар" },
        { "see ", 3, true, { listed[1], listed[3] }, "see @дар @old" },
        { "see .", 4, false, { listed[3] }, "see @old." },
        { "()", 0, true, { listed[3] }, "(@old)" },
        { "x y", 2, false, { listed[3] }, "x [[old]]y" },
        { "д ", 0, true, { listed[3] }, "д[[old]] " },
        { "x ", 1, true, { listed[2], listed[3] }, "x [[two words]] @old" },
    }) do
        local got = put(unpack(case, 1, 4))
        check(("bare where it reads back: %s"):format(case[5]),
            got == case[5], got)
    end
    for name, want in pairs({
        ["2026-07-19T14.03+x"] = "@2026-07-19T14.03+x", ["a(1)"] = "[[a(1)]]",
        ["a,b"] = "[[a,b]]", ["a!"] = "[[a!]]", ["-a"] = "[[-a]]",
        ["🎉a"] = "[[🎉a]]", ["№1"] = "[[№1]]", ["Éa"] = "@Éa",
        ["a\u{a0}b"] = "[[a\u{a0}b]]", ["a\u{3000}b"] = "[[a\u{3000}b]]",
        ["a“b"] = "[[a“b]]", ["a\\b"] = "[[a\\b]]",
    }) do
        local got = palace.links({ name .. ".md" }, "", "")[1]
        check("links: " .. want, got == want, got)
    end

    check("inline code: brackets, as plc reads no @ there",
        put("run `x ` now", 6, true, { listed[3] }) == "run `x [[old]]` now",
        line())
    for text, want in pairs({
        ["```sh\nx "] = "x [[old]]", ["~~~\n```\nx "] = "x [[old]]",
        ["> ```\n> x "] = "> x [[old]]",
        ["```\na\n```\nx "] = "x @old", ["```a```\nx "] = "x @old",
    }) do
        local lines = vim.split(text, "\n")
        vim.api.nvim_buf_set_lines(0, 0, -1, true, lines)
        vim.api.nvim_win_set_cursor(0, { #lines, #lines[#lines] - 1 })
        palace.link(true)
        picked.actions.enter({ listed[3] }, picked)
        check("fences: " .. vim.inspect(text), line() == want, line())
    end
    vim.api.nvim_buf_set_lines(0, 0, -1, true, { "" })

    vim.api.nvim_set_current_line("ab")
    local before = line()
    palace.link(true)
    picked.actions.enter({}, picked)
    check("nothing picked: nothing put", line() == before, line())

    local win = vim.api.nvim_get_current_win()
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    palace.link(false)
    vim.cmd.split()
    vim.cmd.enew()
    picked.actions.enter({ listed[3] }, picked)
    vim.api.nvim_set_current_win(win)
    check("the link lands in the window the picker was opened from",
        line() == "[[old]]" .. before, line())

    vim.api.nvim_set_current_line("ab")
    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    palace.link(true)
    check("ctrl-a: hinted on the list's border, not in fzf-lua's header",
        picked.fzf_opts["--list-label"]:find("ctrl-a", 1, true)
            and picked.actions["ctrl-a"].header == false,
        picked.fzf_opts)
    picked.actions["ctrl-a"].fn({}, { last_query = "new one" })
    local made = vault .. "/notes/triage/new one.md"
    check("ctrl-a: a new name is made in the triage",
        vim.uv.fs_stat(made) ~= nil, made)
    check("ctrl-a: and linked after the cursor",
        line() == "a[[new one]]b", line())

    vim.api.nvim_win_set_cursor(0, { 1, 0 })
    palace.link(false)
    picked.actions["ctrl-a"].fn({}, { last_query = "дар" })
    check("ctrl-a: an existing name is linked, not made again",
        line() == "[[дар]]a[[new one]]b"
            and vim.uv.fs_stat(vault .. "/notes/triage/дар.md") == nil,
        line())

    before = line()
    notes = {}
    palace.link(true)
    picked.actions["ctrl-a"].fn({}, { last_query = "" })
    check("ctrl-a: no query puts nothing, plc says why",
        line() == before and #notes == 1, { line(), notes })
end)
if not ok then
    failed = failed + 1
    io.stdout:write("FAIL error: " .. tostring(err) .. "\n")
end
vim.fn.delete(tmp, "rf")
io.stdout:write(failed == 0 and "ok\n" or ("%d failed\n"):format(failed))
os.exit(failed == 0 and 0 or 1)
