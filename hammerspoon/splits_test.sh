#!/usr/bin/env bash
# Exercises the layout tree in splits.lua in nvim's Lua; Hammerspoon is not
# needed, since the module only touches `hs` inside its functions.
set -euo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat >"$tmp/test.lua" <<'EOF'
package.path = arg[1] .. "/?.lua;" .. package.path
local splits = require("splits")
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

local screen = { x = 0, y = 0, w = 1000, h = 600 }

-- "id=x,y,w,h" per window, by id, so a layout compares as one string.
local function frames(tree)
    local rects, ids, out = splits.layout(tree, screen), {}, {}
    for id in pairs(rects) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
        local r = rects[id]
        out[#out + 1] = id .. "=" .. r.x .. "," .. r.y .. "," .. r.w .. ","
            .. r.h
    end
    return table.concat(out, " ")
end

check("v splits side by side", "1=0,0,500,600 2=500,0,500,600",
    frames(splits.split(nil, 1, 2, "v")))

local pair = splits.split(nil, 1, 2, "v")
local three = splits.split(pair, 2, 3, "h")
check("h inside a split stacks the focused window",
    "1=0,0,500,600 2=500,0,500,300 3=500,300,500,300", frames(three))
check("splitting leaves the old tree as it was",
    "1=0,0,500,600 2=500,0,500,600", frames(pair))

check("removing a window hands its space to the sibling",
    "1=0,0,500,600 3=500,0,500,600", frames(splits.remove(three, 2)))
check("removing from a pair leaves one window on the whole screen",
    "1=0,0,1000,600", frames(splits.remove(pair, 2)))
check("removing a window not in the tree changes nothing",
    frames(three), frames(splits.remove(three, 9)))
check("removing the last window leaves no tree", nil,
    splits.remove(splits.remove(pair, 2), 1))

check("the heir is the sibling that takes the space", 3, splits.heir(three, 2))
check("the heir from below is the window above", 2, splits.heir(three, 3))
check("the heir of a branch is its window nearest", 2, splits.heir(three, 1))
local wide = splits.split(splits.split(nil, 1, 2, "v"), 1, 3, "v")
check("the heir from the right is the branch's rightmost", 3,
    splits.heir(wide, 2))
check("no heir outside the layout", nil, splits.heir(three, 9))

check("splitting with a member moves it there",
    "1=0,0,500,300 2=500,0,500,600 3=0,300,500,300",
    frames(splits.split(three, 1, 3, "h")))
check("splitting from outside starts a new layout",
    "7=0,0,500,600 8=500,0,500,600", frames(splits.split(three, 7, 8, "v")))

-- three: 1 on the left, 2 above 3 on the right.
check("l from a tall window takes the upper of two", 2,
    splits.neighbour(three, 1, "l", screen))
check("j goes to the window below", 3, splits.neighbour(three, 2, "j", screen))
check("k goes to the window above", 2, splits.neighbour(three, 3, "k", screen))
check("h goes left across the divider", 1,
    splits.neighbour(three, 3, "h", screen))
check("no neighbour past the edge", nil,
    splits.neighbour(three, 2, "l", screen))

check("o goes to the next window, left / top first", 2,
    splits.cycle(three, 1))
check("o wraps from the last window to the first", 1, splits.cycle(three, 3))
check("o outside a layout goes nowhere", nil, splits.cycle(three, 9))

local function resized(tree, id, dir, step)
    local t = splits.resize(tree, id, dir, step, screen)
    return t and frames(t)
end
check("l moves the window's own right border right",
    "1=0,0,520,600 2=520,0,480,300 3=520,300,480,300",
    resized(three, 1, "l", 20))
check("h at the right edge moves the window's left border",
    "1=0,0,480,600 2=480,0,520,300 3=480,300,520,300",
    resized(three, 2, "h", 20))
check("j moves the bottom border down",
    "1=0,0,500,600 2=500,0,500,320 3=500,320,500,280",
    resized(three, 2, "j", 20))
check("j at the bottom moves the top border down",
    "1=0,0,500,600 2=500,0,500,320 3=500,320,500,280",
    resized(three, 3, "j", 20))
check("no border that way is a no-op", nil, resized(three, 1, "k", 20))
check("a side never shrinks below one step", nil, resized(pair, 1, "h", 490))
check("resizing leaves the old tree as it was",
    "1=0,0,500,600 2=500,0,500,600", frames(pair))

check("swap trades two windows' places",
    "1=500,0,500,300 2=0,0,500,600 3=500,300,500,300",
    frames(splits.swap(three, 1, 2)))
check("swapping leaves the old tree as it was",
    "1=0,0,500,600 2=500,0,500,300 3=500,300,500,300", frames(three))

local row = splits.split(splits.split(nil, 1, 2, "v"), 2, 3, "v")
check("E gives a row of three equal thirds",
    "1=0,0,333,600 2=333,0,334,600 3=667,0,333,600",
    frames(splits.equalize(row, 3, screen)))
local skewed = splits.resize(splits.resize(three, 1, "l", 100, screen), 2,
    "j", 100, screen)
check("E evens only the run around the window",
    "1=0,0,600,600 2=600,0,400,300 3=600,300,400,300",
    frames(splits.equalize(skewed, 2, screen)))
check("E outside a layout is a no-op", nil,
    splits.equalize(three, 9, screen))

check("ids list the windows left / top first", "1 2 3",
    table.concat(splits.ids(three), " "))
check("has finds a member", true, splits.has(three, 3))
check("has without a layout", false, splits.has(nil, 3))

os.exit(fails == 0 and 0 or 1)
EOF

if nvim --clean --headless -l "$tmp/test.lua" "$dir"; then
    echo "all passed"
else
    exit 1
fi
