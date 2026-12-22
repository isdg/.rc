#!/usr/bin/env bash
# Exercises the screen rotation in displays.lua in nvim's Lua; Hammerspoon
# is not needed, since the module only touches `hs` inside its functions.
set -euo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat >"$tmp/test.lua" <<'LUA'
package.path = arg[1] .. "/?.lua;" .. package.path
local displays = require("displays")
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

-- "from>to" per screen, by id, so a rotation compares as one string.
local function show(screens)
    local nextOf, out = displays.rotation(screens), {}
    for id, to in pairs(nextOf) do out[#out + 1] = id .. ">" .. to end
    table.sort(out)
    return table.concat(out, " ")
end

check("one screen maps to itself", "1>1",
    show({ { id = 1, x = 0, y = 0 } }))
check("two screens swap", "1>2 2>1",
    show({ { id = 1, x = 0, y = 0 }, { id = 2, x = 1920, y = 0 } }))
check("three rotate left to right", "1>3 2>1 3>2",
    show({
        { id = 1, x = 0, y = 0 },
        { id = 2, x = 3840, y = 0 },
        { id = 3, x = 1920, y = 0 },
    }))
check("left of the main screen comes first", "1>2 2>1",
    show({ { id = 1, x = 0, y = 0 }, { id = 2, x = -2560, y = 0 } }))
check("stacked go top down", "1>2 2>3 3>1",
    show({
        { id = 1, x = 0, y = -1080 },
        { id = 2, x = 0, y = 0 },
        { id = 3, x = 1920, y = 0 },
    }))

os.exit(fails == 0 and 0 or 1)
LUA

nvim --clean --headless -l "$tmp/test.lua" "$dir"
