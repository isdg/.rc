-- ============================================================
--                  LAYER: a durable key table
-- ============================================================
-- nvim has no key tables, so a layer is a read-key loop rather than a set of
-- mappings: each key dispatches itself and says whether the layer stays open,
-- which is what tmux gets from `switch-client -T <table>` (see
-- tmux/rc.d/10-layer.conf).
--
-- Being a loop rather than a prefix is what buys the two things a prefix map
-- cannot have: a hint on screen for as long as the layer is up, and no
-- 'timeoutlen' pause, since nothing here is waiting to see if more keys follow.
-- The cost is that getcharstr() blocks -- autocmds do not fire while a layer is
-- open -- so layers are for punctual verbs, not for anything long-running.

local to_latin = require("russian").to_latin

local M = {}

local function reach(keys, typed)
    local out = {}
    for key, entry in pairs(keys) do
        if vim.startswith(key, typed) then out[key] = entry end
    end
    return out
end

-- typed plus ch, or plus its Latin twin when ch alone reaches nothing: one
-- lookup covers a whole layer's worth of Russian twins, where lmap has to make
-- a second mapping for every key it binds (keymaps/leader.lua).
local function extend(keys, typed, ch)
    for _, seq in ipairs({ typed .. ch, typed .. (to_latin[ch] or "") }) do
        if seq ~= typed and next(reach(keys, seq)) then return seq end
    end
end

local function sorted(keys)
    local order = vim.tbl_keys(keys)
    table.sort(order, function(a, b)
        if a:lower() ~= b:lower() then return a:lower() < b:lower() end
        return a > b -- 'T' after 't', so a pair reads as one entry
    end)
    return order
end

local function hint(name, keys)
    local chunks = { { "-- " .. name .. " --  ", "ModeMsg" } }
    for _, key in ipairs(sorted(keys)) do
        chunks[#chunks + 1] = { key, "Special" }
        chunks[#chunks + 1] = { " " .. keys[key].desc .. "   " }
    end
    return chunks
end

-- An echo wider than the command line raises a hit-enter prompt, so a hint
-- that does not fit loses its tail instead.
local function fit(chunks)
    local room, out = vim.v.echospace, {}
    for _, chunk in ipairs(chunks) do
        room = room - vim.fn.strdisplaywidth(chunk[1])
        if room < 0 then break end
        out[#out + 1] = chunk
    end
    return out
end

-- One key a line, with an arrow on a sub-layer: the whole layer, where the
-- hint has to drop whatever overflows the command line.
function M.help_lines(keys)
    local width = 0
    for key in pairs(keys) do width = math.max(width, #key) end
    local lines = {}
    for _, key in ipairs(sorted(keys)) do
        local entry = keys[key]
        lines[#lines + 1] = ("  %-" .. width .. "s  %s%s  "):format(key,
            entry.desc, entry.keys and " ->" or "")
    end
    return lines
end

-- A borderless float above the command line, at the right edge.
local function show_help(keys)
    local lines = M.help_lines(keys)
    local buf = vim.api.nvim_create_buf(false, true)
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    local width = math.max(unpack(vim.tbl_map(vim.fn.strdisplaywidth, lines)))
    local height = math.min(#lines, vim.o.lines - vim.o.cmdheight - 2)
    local win = vim.api.nvim_open_win(buf, false, {
        relative = "editor", style = "minimal", border = "none",
        row = vim.o.lines - vim.o.cmdheight - 1 - height,
        col = vim.o.columns - width, width = width, height = height,
        focusable = false, noautocmd = true,
    })
    vim.cmd.redraw()
    return win
end

local function hide_help(win)
    if win and vim.api.nvim_win_is_valid(win) then
        vim.api.nvim_win_close(win, true)
    end
end

-- Every verb the layer reaches, sub-layers walked: { keys, label, run } in
-- hint order, the label being the descs along the way.
function M.flatten(keys, prefix, label)
    local out = {}
    for _, key in ipairs(sorted(keys)) do
        local entry = keys[key]
        local seq = (prefix or "") .. key
        local desc = (label and label .. " > " or "") .. entry.desc
        if entry.keys then
            vim.list_extend(out, M.flatten(entry.keys, seq, desc))
        else
            out[#out + 1] = { keys = seq, label = desc, run = entry.run }
        end
    end
    return out
end

-- The verbs in fzf, framed by fzf#wrap like the other fzf.vim pickers; the
-- pick runs as if its keys were typed.
local function pick(keys)
    local verbs, lines, width = M.flatten(keys), {}, 0
    for _, v in ipairs(verbs) do width = math.max(width, #v.keys) end
    for i, v in ipairs(verbs) do
        lines[i] = ("%-" .. width .. "s  %s"):format(v.keys, v.label)
    end
    vim.fn["fzf#run"](vim.fn["fzf#wrap"]("layer", {
        source = lines,
        options = { "+m", "--prompt", "Keys:> " },
        sink = function(line)
            local seq = line:match("^(%S+)")
            for _, v in ipairs(verbs) do
                if v.keys == seq then
                    if type(v.run) == "function" then v.run()
                    else vim.cmd(v.run) end
                    return
                end
            end
        end,
    }))
end

-- Read chars until they spell a key: its entry, or nil when they leave.
-- "/" toggles the help, unless the layer binds it; the help stays up for the
-- keys typed next, and the second value says whether it was up. ":" leaves
-- for a fuzzy pick of every verb below.
local function read(name, keys, help)
    local typed, win = "", help and show_help(keys) or nil
    repeat
        vim.api.nvim_echo(fit(hint(name, reach(keys, typed))), false, {})
        local ok, ch = pcall(vim.fn.getcharstr)
        -- Cleared before the action draws.
        vim.api.nvim_echo({ { "" } }, false, {})
        if not ok then break end -- <C-c>
        if ch == ":" and typed == "" and not keys[":"] then
            hide_help(win)
            return { run = function() pick(keys) end }, win ~= nil
        elseif ch == "/" and typed == "" and not keys["/"] then
            if win then hide_help(win); win = nil else win = show_help(keys) end
        else
            typed = extend(keys, typed, ch)
        end
    until not typed or keys[typed]
    hide_help(win)
    return typed and keys[typed], win ~= nil
end

--- Open a layer and run keys until one of them ends it.
--- keys: { [chars] = { desc = "shown in the hint", run = cmd|fn, stay = ... } }
---       or { desc = ..., name = "SUB", keys = {...} } to hand off to a sub-layer
--- A key of several chars is typed in turn, the hint narrowing as it goes; no
--- key may be a prefix of another, since the shorter one would always win.
--- "/" shows every key in a float, kept up through sub-layers and stays;
--- ":" fuzzy-picks a verb from this layer down.
--- Esc, <C-c> and any unbound key leave, matching how the tmux tables behave;
--- `stay` is the per-key opt-in that makes a verb repeat: true, or a function
--- asked before the verb runs, for a verb that only sometimes may keep keys.
--- A sub-layer replaces its parent rather than nesting inside it, so leaving
--- one leaves them all -- which is what `switch-client -T splits` does to the
--- plugins table.
function M.open(name, keys, help)
    while true do
        local entry
        entry, help = read(name, keys, help)
        if not entry then return end
        if entry.keys then return M.open(entry.name, entry.keys, help) end
        local stay = entry.stay
        if type(stay) == "function" then stay = stay() end
        local ok, err = pcall(function()
            if type(entry.run) == "function" then entry.run() else vim.cmd(entry.run) end
        end)
        if not ok then
            vim.notify(err, vim.log.levels.ERROR)
            return -- a layer that keeps going after an error hides the error
        end
        if not stay then return end
    end
end

return M
