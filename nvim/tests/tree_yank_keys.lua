-- <leader>y{f,p,P} in nvim-tree copy the entry under the cursor, against the
-- installed nvim-tree and an in-memory clipboard:
--   nvim --clean --headless -l nvim/tests/tree_yank_keys.lua
local nvim = vim.fs.dirname(vim.fs.dirname(vim.fs.abspath(arg[0])))
local plugin = vim.fn.stdpath("data") .. "/lazy/nvim-tree.lua"
if vim.fn.isdirectory(plugin) == 0 then
    io.stdout:write("SKIP nvim-tree is not installed\n")
    os.exit(0)
end
vim.opt.rtp:prepend(nvim)
vim.opt.rtp:append(plugin)

local clip = { { "C" }, "v" }
vim.g.clipboard = {
    name = "test",
    copy = { ["+"] = function(lines, regtype) clip = { lines, regtype } end },
    paste = { ["+"] = function() return clip end },
}
vim.g.mapleader = " "
vim.notify = function() end

local root = vim.fn.resolve(vim.fn.tempname())
vim.fn.mkdir(root .. "/d", "p")
vim.fn.writefile({}, root .. "/d/f.lua")
vim.cmd.cd(vim.fn.fnameescape(root))
dofile(nvim .. "/lua/plugins/nav.lua")[1].config()
require("nvim-tree.api").tree.open()

local failed = 0
local function check(name, got, want)
    local ok = vim.deep_equal(got, want)
    if not ok then failed = failed + 1 end
    io.stdout:write(("%s %s%s\n"):format(ok and "PASS" or "FAIL", name,
        ok and "" or ("  -- got " .. vim.inspect(got))))
end

-- Puts the cursor on the tree line ending in entry, types keys and returns
-- the clipboard.
local function yank(entry, keys)
    vim.api.nvim_win_set_cursor(0,
        { vim.fn.search("\\V" .. entry .. "\\$", "w"), 0 })
    clip = { { "C" }, "v" }
    vim.api.nvim_feedkeys(vim.keycode(keys), "mx", false)
    return clip[1][1]
end

require("nvim-tree.api").tree.expand_all()
check("<leader>yf copies the entry's name", yank("f.lua", " yf"), "f.lua")
check("<leader>yp copies its absolute path", yank("f.lua", " yp"),
    root .. "/d/f.lua")
check("<leader>yP copies its cwd-relative path", yank("f.lua", " yP"),
    "d/f.lua")
check("<leader>yf works on a directory", yank(" d", " yf"), "d")
check("<leader>на is the Russian twin of <leader>yf", yank("f.lua", " на"),
    "f.lua")

os.exit(failed == 0 and 0 or 1)
