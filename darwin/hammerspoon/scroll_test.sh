#!/usr/bin/env bash
# Exercises scroll.lua's entry in nvim's Lua against a stub `hs`: the mode is
# live before tmux answers, and nothing scrolls until the pointer is aimed.
set -euo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat >"$tmp/test.lua" <<'LUA'
package.path = arg[1] .. "/?.lua;" .. package.path
package.loaded.splits = { member = function() return false end }
local fails = 0

local function check(what, want, got)
    if want == got then
        io.write("ok   ", what, "\n")
    else
        io.write("FAIL ", what, ": want ", tostring(want), ", got ",
            tostring(got), "\n")
        fails = fails + 1
    end
end

local bundle, lookup, giveUp, frame, onKey, bordered
local log = {}
local function post(entry)
    return { post = function() log[#log + 1] = entry end }
end
local function timer() return { stop = function() end } end

local types = { keyDown = 1, keyUp = 2, flagsChanged = 3, mouseMoved = 4 }
local rect = { x = 0, y = 0, w = 1000, h = 500 }
local screen = { fullFrame = function() return rect end }
local win = {
    id = function() return 1 end,
    frame = function() return rect end,
    screen = function() return screen end,
    application = function()
        return { bundleID = function() return bundle end }
    end,
}
local canvas = {
    level = function() end,
    behaviorAsLabels = function() end,
    clickActivating = function() end,
    canvasMouseEvents = function() end,
    show = function() bordered = true end,
    delete = function() bordered = false end,
}

hs = {
    configdir = "/nonexistent/darwin/hammerspoon",
    fs = {
        attributes = function() return {} end,
        symlinkAttributes = function() end,
    },
    keycodes = { map = { [38] = "j" } },
    mouse = {
        absolutePosition = function() return { x = 7, y = 7 } end,
        getCurrentScreen = function() return screen end,
    },
    screen = { mainScreen = function() return screen end },
    window = { frontmostWindow = function() return win end },
    canvas = {
        windowLevels = {},
        new = function() return setmetatable({}, { __index = canvas }) end,
    },
    task = {
        new = function(_, done)
            lookup = done
            return {
                start = function(self) return self end,
                terminate = function() end,
            }
        end,
    },
    timer = {
        doEvery = function(_, f) frame = f return timer() end,
        doAfter = function(_, f) giveUp = f return timer() end,
    },
    eventtap = {
        new = function(_, f)
            onKey = f
            return { start = function() end, stop = function() end }
        end,
        event = {
            types = types,
            newMouseEvent = function(_, p)
                return post(("move %d,%d"):format(p.x, p.y))
            end,
            newScrollEvent = function(_, _, unit) return post(unit) end,
        },
    },
    hotkey = { modal = { new = function()
        return { bind = function() end }
    end } },
}

local mode
local new = hs.hotkey.modal.new
hs.hotkey.modal.new = function() mode = new() return mode end
local scroll = require("scroll")
scroll.bind({}, "j")

local function enter(app)
    bundle, lookup, giveUp, log = app, nil, nil, {}
    mode:entered()
end
local function holdJ()
    onKey({
        getFlags = function() return {} end,
        getType = function() return types.keyDown end,
        getKeyCode = function() return 38 end,
    })
    for _ = 1, 3 do frame() end
end
local function seen() return table.concat(log, " ") end

-- Two panes side by side, the right one active, 100x49 plus the status row.
local RIGHT = "1797990478 50 0 50 49 100 49 on\n"
local GHOSTTY = "com.mitchellh.ghostty"

enter(GHOSTTY)
check("border is up before tmux answers", true, bordered)
holdJ()
check("nothing scrolls before the aim", "", seen())
lookup(0, RIGHT)
check("aims at the active pane", "move 750,245", seen())
holdJ()
check("then scrolls by lines", "move 750,245 line", seen())
mode:exited()
check("exit puts the pointer back", "move 750,245 line move 7,7", seen())

enter(GHOSTTY)
lookup(0, "")
check("no tmux client: window centre", "move 500,250", seen())
mode:exited()

enter(GHOSTTY)
giveUp()
lookup(0, RIGHT)
check("a late answer is ignored", "move 500,250", seen())
mode:exited()

enter(GHOSTTY)
mode:exited()
lookup(0, RIGHT)
check("leaving cancels the aim", "move 7,7", seen())

enter("com.apple.Safari")
check("other apps never ask tmux", nil, lookup)
holdJ()
check("and scroll at once", "move 500,250 pixel pixel pixel", seen())
mode:exited()

os.exit(fails == 0 and 0 or 1)
LUA

nvim --clean --headless -l "$tmp/test.lua" "$dir"
