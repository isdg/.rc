#!/usr/bin/env bash
# Exercises hints.labels, hints.cut and hints.target (hints.lua) in nvim's
# Lua; Hammerspoon is not needed, since the module only touches `hs` inside
# its functions.
set -euo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat >"$tmp/test.lua" <<'EOF'
package.path = arg[1] .. "/?.lua;" .. package.path
local hints = require("hints")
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

-- True when every label has length `len` and none repeats.
local function uniform(labels, len)
    local seen = {}
    for _, l in ipairs(labels) do
        if #l ~= len or seen[l] then return false end
        seen[l] = true
    end
    return true
end

local function rect(r)
    if not r then return "nil" end
    return r.x .. "," .. r.y .. "," .. r.w .. "," .. r.h
end

check("no targets, no labels", 0, #hints.labels(0, "abc"))
check("one letter while they suffice", "a b c",
    table.concat(hints.labels(3, "abc"), " "))
check("two letters past the alphabet", "aa ab ac ba",
    table.concat(hints.labels(4, "abc"), " "))
check("exactly k^2 stays at two", true, uniform(hints.labels(9, "abc"), 2))
check("k^2 + 1 goes to three", true, uniform(hints.labels(10, "abc"), 3))
check("a full page of links", true,
    uniform(hints.labels(400, "fjdkslaghrueiwoqptyvmcnxbz"), 2))

local a = { x = 0, y = 0, w = 100, h = 50 }
check("overlap", "50,10,50,40", rect(hints.cut(a, { x = 50, y = 10, w = 80,
    h = 80 })))
check("inside", "10,10,5,5", rect(hints.cut(a, { x = 10, y = 10, w = 5,
    h = 5 })))
check("apart", "nil", rect(hints.cut(a, { x = 200, y = 0, w = 10, h = 10 })))
check("touching edges", "nil", rect(hints.cut(a, { x = 100, y = 0, w = 10,
    h = 10 })))

local asked = false
local function acts(list)
    return function() asked = true return list end
end
check("a button anywhere", true, hints.target("AXButton", true, acts({})))
check("a web row holds links", false, hints.target("AXRow", true,
    acts({ "AXPress" })))
check("web never asks for actions", false, asked)
check("a native row", true, hints.target("AXRow", false, acts({})))
check("a native image that opens", true, hints.target("AXImage", false,
    acts({ "AXOpen", "AXShowMenu" })))
check("a native group that presses", true, hints.target("AXGroup", false,
    acts({ "AXPress" })))
check("a native text with a menu only", false, hints.target("AXStaticText",
    false, acts({ "AXShowMenu" })))
check("no actions at all", false, hints.target("AXGroup", false, acts(nil)))

os.exit(fails == 0 and 0 or 1)
EOF

if nvim --clean --headless -l "$tmp/test.lua" "$dir"; then
    echo "all passed"
else
    exit 1
fi
