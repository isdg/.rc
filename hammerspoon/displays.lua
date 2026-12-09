-- ============================================================
--   displays — every window to the next display, and back
-- ============================================================
-- Two displays trade their windows, so a second press undoes the first;
-- more rotate left to right. Or all of them gather on the focused one's.
-- A window keeps its place relative to its screen. Native fullscreen
-- windows own a Space and stay put.

local M = {}

-- Each screen id to the next one's, ordered left to right, then top down.
function M.rotation(screens)
    local order = {}
    for i, s in ipairs(screens) do order[i] = s end
    table.sort(order, function(a, b)
        if a.x ~= b.x then return a.x < b.x end
        return a.y < b.y
    end)
    local nextOf = {}
    for i, s in ipairs(order) do
        nextOf[s.id] = order[i % #order + 1].id
    end
    return nextOf
end

-- The screens as rotation takes them, and the screens themselves by id.
local function screens()
    local list, byId = {}, {}
    for _, s in ipairs(hs.screen.allScreens()) do
        local f = s:fullFrame()
        list[#list + 1] = { id = s:id(), x = f.x, y = f.y }
        byId[s:id()] = s
    end
    return list, byId
end

-- Every window to the screen `to` maps its own to.
local function moveAll(to, byId)
    local splits = require("splits")
    for _, w in ipairs(hs.window.allWindows()) do
        local s = w:screen()
        if s and to[s:id()] ~= s:id() and w:isStandard()
            and not w:isMinimized() and not w:isFullScreen()
            and not splits.member(w:id()) then
            w:moveToScreen(byId[to[s:id()]])
        end
    end
    splits.rehome(to)
end

function M.swap()
    local list, byId = screens()
    if #list < 2 then
        hs.alert.show("One display")
        return
    end
    moveAll(M.rotation(list), byId)
end

-- Every window onto the screen of the focused one.
function M.gather()
    local list, byId = screens()
    if #list < 2 then
        hs.alert.show("One display")
        return
    end
    local here, to = hs.screen.mainScreen():id(), {}
    for _, s in ipairs(list) do to[s.id] = here end
    moveAll(to, byId)
end

function M.bind(mods, gatherMods, key)
    hs.hotkey.bind(mods, key, M.swap)
    hs.hotkey.bind(gatherMods, key, M.gather)
end

return M
