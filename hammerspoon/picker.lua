-- ============================================================
--  picker — every window in one filterable list, recent first
-- ============================================================

local M = {}

-- wins: front to back, each { id, title, app }, repeats allowed. The focused
-- window goes last, so Enter on the first row is the previous window. mark(id)
-- may give an image for the row's icon slot, where an unmarked row shows an
-- arrow; marking text instead would break the chooser's search.
function M.rows(wins, focused, mark)
    local rows, seen, own = {}, {}, nil
    for _, w in ipairs(wins) do
        if not seen[w.id] then
            seen[w.id] = true
            local row = {
                text = w.title ~= "" and w.title or w.app,
                subText = w.app,
                image = mark and mark(w.id) or nil,
                id = w.id,
            }
            if w.id == focused then
                own = row
            else
                rows[#rows + 1] = row
            end
        end
    end
    rows[#rows + 1] = own
    return rows
end

-- A dot of `color` for a row's icon slot.
function M.swatch(color)
    local c = hs.canvas.new({ x = 0, y = 0, w = 32, h = 32 })
    c[1] = { type = "circle", action = "fill", fillColor = color, radius = 7 }
    local image = c:imageFromCanvas()
    c:delete()
    return image
end

local function describe(w)
    local app = w:application()
    return {
        id = w:id(),
        title = w:title() or "",
        app = app and app:name() or "",
        win = w,
    }
end

-- orderedWindows is front to back but skips minimized windows and hidden
-- apps; allWindows brings those in after it. pid, if given, keeps only that
-- process's windows.
function M.windows(pid)
    local list = {}
    local sources = { hs.window.orderedWindows(), hs.window.allWindows() }
    for _, source in ipairs(sources) do
        for _, w in ipairs(source) do
            if w:isStandard() and (not pid or w:pid() == pid) then
                list[#list + 1] = describe(w)
            end
        end
    end
    return list
end

-- The frontmost app rather than the focused window's, so an app with no
-- window focused (Finder on the desktop, all minimized) still lists its own.
function M.frontApp()
    local app = hs.application.frontmostApplication()
    return M.windows(app and app:pid())
end

local function focus(choice)
    local w = choice and hs.window.get(choice.id)
    if not w then return end
    if w:isMinimized() then w:unminimize() end
    local app = w:application()
    if app and app:isHidden() then app:unhide() end
    w:focus()
end

local chooser -- one for every binding, so any picker key closes an open one

-- list() gives the windows to pick from: M.windows by default.
function M.bind(mods, key, mark, list)
    list = list or M.windows
    if not chooser then
        chooser = hs.chooser.new(focus)
        chooser:searchSubText(true)
    end
    hs.hotkey.bind(mods, key, function()
        if chooser:isVisible() then
            chooser:hide()
            return
        end
        local focused = hs.window.focusedWindow()
        chooser:choices(M.rows(list(), focused and focused:id(), mark))
        chooser:query("")
        chooser:show()
    end)
end

return M
