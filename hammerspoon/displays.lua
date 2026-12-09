-- ============================================================
--   displays — every window to the next display, and back
-- ============================================================
-- Two displays trade their windows, so a second press undoes the first;
-- more rotate left to right. A window keeps its place relative to its
-- screen. Native fullscreen windows own a Space and stay put.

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

function M.swap()
    local screens, byId = {}, {}
    for _, s in ipairs(hs.screen.allScreens()) do
        local f = s:fullFrame()
        screens[#screens + 1] = { id = s:id(), x = f.x, y = f.y }
        byId[s:id()] = s
    end
    if #screens < 2 then
        hs.alert.show("One display")
        return
    end
    local nextOf = M.rotation(screens)
    local splits = require("splits")
    for _, w in ipairs(hs.window.allWindows()) do
        local s = w:screen()
        if s and w:isStandard() and not w:isMinimized()
            and not w:isFullScreen() and not splits.member(w:id()) then
            w:moveToScreen(byId[nextOf[s:id()]])
        end
    end
    splits.rehome(nextOf)
end

function M.bind(mods, key)
    hs.hotkey.bind(mods, key, M.swap)
end

return M
