#!/usr/bin/env bash
# Runs init.lua in nvim's Lua with every module and `hs` stubbed: the reload
# watcher must outlive a garbage collection and a module that fails to load,
# and answer to .lua files only.
set -euo pipefail

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat >"$tmp/test.lua" <<'LUA'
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

local function nop() end
require = function()
    return { bind = nop, start = nop, mark = nop, frontApp = nop }
end

local reloads = 0
local alive = setmetatable({}, { __mode = "k" })
hs = {
    configdir = "/config",
    reload = function() reloads = reloads + 1 end,
    alert = { show = nop },
    pathwatcher = {
        new = function(_, changed)
            local watcher = { changed = changed }
            function watcher:start() return self end
            alive[watcher] = true
            return watcher
        end,
    },
}

dofile(arg[1] .. "/init.lua")
collectgarbage()
collectgarbage()

local watcher = next(alive)
check("the watcher survives a collection", true, watcher ~= nil)
if watcher then
    watcher.changed({ "/config/notes.txt" })
    check("other files do not reload", 0, reloads)
    watcher.changed({ "/config/a.lua", "/config/b.lua" })
    check("a .lua change reloads once", 1, reloads)
end

configWatcher, watcher = nil, nil
collectgarbage()
collectgarbage()
require = function(name)
    if name ~= "hs.ipc" then error(name .. " is broken") end
end
check("a broken module fails the load", false,
    (pcall(dofile, arg[1] .. "/init.lua")))
collectgarbage()
collectgarbage()
check("and the watcher is there for its fix", true, next(alive) ~= nil)

os.exit(fails == 0 and 0 or 1)
LUA

nvim --clean --headless -l "$tmp/test.lua" "$dir"
