-- ============================================================
--  splits — tmux-style window layouts: Alt+W s v / s h
-- ============================================================
-- A layout is a binary tree: a leaf is { win = id }, a branch is
-- { axis = "v" | "h", ratio = 0..1, a = node, b = node } with a on the
-- left / top. v names a vertical divider (side by side), as in tmux and nvim.

local M = {}

-- Pure tree functions: no `hs` here, so splits_test.sh runs them headless.

local function leaf(id) return { win = id } end

function M.has(tree, id)
    if not tree then return false end
    if tree.win then return tree.win == id end
    return M.has(tree.a, id) or M.has(tree.b, id)
end

function M.ids(tree, out)
    out = out or {}
    if tree.win then
        out[#out + 1] = tree.win
        return out
    end
    M.ids(tree.a, out)
    return M.ids(tree.b, out)
end

-- A copy of the tree with each leaf swapped for fn(id). Every change goes
-- through a copy, so the tree before it can be put back.
local function map(node, fn)
    if node.win then return fn(node.win) end
    return { axis = node.axis, ratio = node.ratio, a = map(node.a, fn),
        b = map(node.b, fn) }
end

-- The focused window gives up its right (v) or bottom (h) half to `new`,
-- which leaves its old place if it had one; from a window outside the
-- tree, a new layout of the two.
function M.split(tree, focused, new, axis)
    local pair = { axis = axis, ratio = 0.5, a = leaf(focused), b = leaf(new) }
    if not M.has(tree, focused) then return pair end
    return map(M.remove(tree, new), function(id)
        return id == focused and pair or leaf(id)
    end)
end

function M.swap(tree, id, other)
    return map(tree, function(w)
        return leaf(w == id and other or w == other and id or w)
    end)
end

-- A copy without `id`, whose parent collapses into the sibling; nil once the
-- last window goes.
function M.remove(tree, id)
    if tree.win then
        if tree.win == id then return nil end
        return leaf(tree.win)
    end
    local a, b = M.remove(tree.a, id), M.remove(tree.b, id)
    if not a then return b end
    if not b then return a end
    return { axis = tree.axis, ratio = tree.ratio, a = a, b = b }
end

-- The window of the sibling that takes `id`'s space on removal, the one
-- nearest `id`; nil when `id` is not in the layout.
function M.heir(tree, id)
    if tree.win then return nil end
    if tree.a.win == id then return M.ids(tree.b)[1] end
    if tree.b.win == id then
        local ids = M.ids(tree.a)
        return ids[#ids]
    end
    return M.heir(tree.a, id) or M.heir(tree.b, id)
end

local function span(branch, rect)
    return branch.axis == "v" and rect.w or rect.h
end

-- The rects of a branch's two sides, in whole points.
local function halves(branch, rect)
    local cut = math.floor(span(branch, rect) * branch.ratio + 0.5)
    if branch.axis == "v" then
        return { x = rect.x, y = rect.y, w = cut, h = rect.h },
            { x = rect.x + cut, y = rect.y, w = rect.w - cut, h = rect.h }
    end
    return { x = rect.x, y = rect.y, w = rect.w, h = cut },
        { x = rect.x, y = rect.y + cut, w = rect.w, h = rect.h - cut }
end

-- { [id] = { x, y, w, h } } for every window.
function M.layout(tree, rect, out)
    out = out or {}
    if tree.win then
        out[tree.win] = rect
        return out
    end
    local a, b = halves(tree, rect)
    M.layout(tree.a, a, out)
    return M.layout(tree.b, b, out)
end

-- The branches above `id`, outermost first: { node, rect, side = a | b }.
local function ancestors(node, id, rect, out)
    out = out or {}
    if node.win then return node.win == id and out or nil end
    local a, b = halves(node, rect)
    out[#out + 1] = { node = node, rect = rect, side = "a" }
    if ancestors(node.a, id, a, out) then return out end
    out[#out].side = "b"
    if ancestors(node.b, id, b, out) then return out end
    out[#out] = nil
end

-- The nearest branch above `id` on `axis` with `id` on `side`.
local function nearest(path, axis, side)
    for i = #path, 1, -1 do
        if path[i].node.axis == axis and path[i].side == side then
            return path[i]
        end
    end
end

local MOVES = { h = { "v", -1 }, l = { "v", 1 }, k = { "h", -1 },
    j = { "h", 1 } }

-- The border moves `step` points toward dir, as tmux names it: the window's
-- own right / bottom border, else its left / top one at the screen's edge.
-- nil when there is no such border or a side would drop below one step.
function M.resize(tree, id, dir, step, rect)
    tree = map(tree, leaf)
    local axis, sign = MOVES[dir][1], MOVES[dir][2]
    local path = ancestors(tree, id, rect)
    local at = nearest(path, axis, "a") or nearest(path, axis, "b")
    if not at then return nil end
    local whole = span(at.node, at.rect)
    local cut = math.floor(whole * at.node.ratio + 0.5) + sign * step
    if cut < step or whole - cut < step then return nil end
    at.node.ratio = cut / whole
    return tree
end

-- What a run of `axis` splits divides between: windows and other-axis
-- branches alike.
local function shares(node, axis)
    if node.win or node.axis ~= axis then return 1 end
    return shares(node.a, axis) + shares(node.b, axis)
end

local function even(node, axis)
    if node.win or node.axis ~= axis then return end
    node.ratio = shares(node.a, axis) / shares(node, axis)
    even(node.a, axis)
    even(node.b, axis)
end

-- Equal shares across the run of same-axis splits holding `id`, like tmux's
-- select-layout -E; nil when `id` is not in a layout.
function M.equalize(tree, id, rect)
    tree = map(tree, leaf)
    local path = ancestors(tree, id, rect)
    if not path or #path == 0 then return nil end
    local top = #path
    local axis = path[top].node.axis
    while top > 1 and path[top - 1].node.axis == axis do top = top - 1 end
    even(path[top].node, axis)
    return tree
end

local function overlap(lo1, len1, lo2, len2)
    return lo1 < lo2 + len2 and lo2 < lo1 + len1
end

-- g shares the edge of f that faces dir, along some of its length.
local function touches(f, g, dir)
    if dir == "h" or dir == "l" then
        local edge = dir == "h" and g.x + g.w == f.x or f.x + f.w == g.x
        return edge and overlap(f.y, f.h, g.y, g.h)
    end
    local edge = dir == "k" and g.y + g.h == f.y or f.y + f.h == g.y
    return edge and overlap(f.x, f.w, g.x, g.w)
end

-- The window one step from `id` toward dir (h j k l), nil at the edge.
-- Of several, the one whose centre lines up best, then the top / left one.
function M.neighbour(tree, id, dir, rect)
    local rects = M.layout(tree, rect)
    local f = rects[id]
    local across = (dir == "h" or dir == "l") and "y" or "x"
    local size = across == "y" and "h" or "w"
    local centre = f[across] + f[size] / 2
    local best, bestGap
    for other, g in pairs(rects) do
        if touches(f, g, dir) then
            local gap = math.abs(g[across] + g[size] / 2 - centre)
            if not best or gap < bestGap
                or gap == bestGap and g[across] < rects[best][across] then
                best, bestGap = other, gap
            end
        end
    end
    return best
end

-- The window after `id`, left / top first and wrapping, as tmux's :.+ does;
-- nil when `id` is not in the layout.
function M.cycle(tree, id)
    local ids = M.ids(tree)
    for i, w in ipairs(ids) do
        if w == id then return ids[i % #ids + 1] end
    end
end

-- Hammerspoon side ----------------------------------------------------------

local picker = require("picker")

local STORE = "splits"
local STEP = 20  -- points per HJKL press
local SLACK = 4  -- points a window may overrun its tile by rounding
local BORDER = 5 -- indicator thickness; scroll mode's, in another colour
local COLOR = { red = 0.95, green = 0.7, blue = 0.25, alpha = 0.95 }
-- A zoomed member covers the rest, so its border is the only sign of it.
local ZOOMED = { red = 0.3, green = 0.8, blue = 0.65, alpha = 0.95 }

local tree     -- the layout; nil when there is none
local screenId -- the screen it lives on
-- Members' windows by id. Kept rather than looked up: hs.window.get walks
-- every app's windows, which stalls for seconds when one is napping.
local wins = {}
local last     -- id of the window focused before the current one
-- The member f maximized; focusing another member or changing the layout
-- puts it back in its tile.
local zoomed
-- The member focused last and the one before it, for ; to go back to.
-- Windows outside the layout focused in between do not count.
local here, prior
local layer    -- the key table while the layer is open
local picking  -- { from = window, axis, found = { [id] = window } }
local tap, border, chooser, watcher, screens -- held against GC

local function area()
    local screen = screenId and hs.screen.find(screenId)
    return (screen or hs.screen.mainScreen()):frame()
end

local function save()
    for id in pairs(wins) do
        if not M.has(tree, id) then wins[id] = nil end
    end
    if not M.has(tree, zoomed) then zoomed = nil end
    if not M.has(tree, here) then here = nil end
    if not M.has(tree, prior) then prior = nil end
    if tree then
        hs.settings.set(STORE, { tree = tree, screen = screenId })
    else
        hs.settings.clear(STORE)
    end
end

-- A window smaller than its tile only leaves a gap; one that overruns it
-- covers a neighbour, which is what an app refusing its frame looks like.
local function overruns(f, r)
    return f.x < r.x - SLACK or f.y < r.y - SLACK
        or f.x + f.w > r.x + r.w + SLACK or f.y + f.h > r.y + r.h + SLACK
end

-- Every member to its tile, the zoomed one to the whole area; returns the
-- first window that did not fit.
local function place()
    local bad
    local whole = area()
    for id, r in pairs(M.layout(tree, whole)) do
        local w = wins[id]
        if w then
            if w:isMinimized() then w:unminimize() end
            local app = w:application()
            if app and app:isHidden() then app:unhide() end
            if id == zoomed then r = whole end
            w:setFrame(r)
            if not bad and overruns(w:frame(), r) then bad = w end
        end
    end
    return bad
end

-- After windows leave: one left is no layout and maximizes like any window
-- outside one; otherwise the rest close over the gap.
local function settle()
    if tree and tree.win then
        if wins[tree.win] then wins[tree.win]:maximize() end
        tree = nil
    elseif tree then
        place()
    end
    save()
end

local function drop(id)
    if not M.has(tree, id) then return end
    tree = M.remove(tree, id)
    settle()
end

-- Apply a changed tree, or put `before` back when a window will not fit;
-- windows that only the change held maximize again.
local function change(new, before, loud)
    if not new then return false end
    tree = new
    zoomed = nil
    local bad = place()
    if not bad then
        save()
        return true
    end
    tree = before
    if tree then place() end
    for _, id in ipairs(M.ids(new)) do
        if not M.has(tree, id) and wins[id] then wins[id]:maximize() end
    end
    save()
    if loud then
        hs.alert.show(bad:application():name() .. " won't fit there")
    end
    return false
end

-- `prior` comes up last but one, so the run of focus events this sets off
-- ends by leaving it the member before `win`.
local function raise(win)
    for id, w in pairs(wins) do
        if id ~= win:id() and id ~= prior then w:focus() end
    end
    if wins[prior] then wins[prior]:focus() end
    win:focus()
end

-- Focus arriving at a member from outside the layout brings the rest of it
-- forward, unless it is zoomed: focusing the rest would end the zoom. Moving
-- inside does not raise, which ends the run of focus events raising sets off.
local function focused(win)
    local from = last
    last = win and win:id()
    if not win or not M.has(tree, last) then return end
    if last ~= here then here, prior = last, here end
    if last ~= zoomed then zoomed = nil end
    place()
    if M.has(tree, from) or last == zoomed then return end
    raise(win)
end

local function member()
    local w = hs.window.focusedWindow()
    if w and M.has(tree, w:id()) then return w end
end

local function go(dir)
    local w = member()
    local id = w and M.neighbour(tree, w:id(), dir, area())
    if id and wins[id] then wins[id]:focus() end
end

local function cycle()
    local w = member()
    local id = w and M.cycle(tree, w:id())
    if id and wins[id] then wins[id]:focus() end
end

local function back()
    if member() and wins[prior] then wins[prior]:focus() end
end

local function grow(dir)
    local w = member()
    if w then change(M.resize(tree, w:id(), dir, STEP, area()), tree) end
end

local function move(dir)
    local w = member()
    local id = w and M.neighbour(tree, w:id(), dir, area())
    if id then change(M.swap(tree, w:id(), id), tree, true) end
end

local function equalize()
    local w = member()
    if w then change(M.equalize(tree, w:id(), area()), tree, true) end
end

-- Like tmux's break-pane -d, the window goes behind the layout: focus on the
-- heir arrives from outside it, so focused() raises the rest over the window.
local function out()
    local w = member()
    if not w then return end
    local heir = wins[M.heir(tree, w:id())]
    drop(w:id())
    if heir then heir:focus() end
end

-- Like break-pane without -d: the window stays focused and fills the screen
-- over the rest, which close the gap behind it.
local function outMaximized()
    local w = member()
    if not w then return end
    drop(w:id())
    w:maximize()
end

-- Back from a zoom the rest come forward too: another app may cover them.
local function zoom()
    local w = member()
    if not w then return end
    zoomed = zoomed ~= w:id() and w:id() or nil
    place()
    if not zoomed then raise(w) end
end

local function pick(axis)
    local w = hs.window.focusedWindow()
    if not w then return end
    local all, rows, found = picker.windows(), {}, {}
    for _, d in ipairs(all) do found[d.id] = d.win end
    for _, r in ipairs(picker.rows(all, w:id(), M.mark)) do
        if r.id ~= w:id() then rows[#rows + 1] = r end
    end
    picking = { from = w, axis = axis, found = found }
    chooser:choices(rows)
    chooser:query("")
    chooser:show()
end

local function chosen(choice)
    local new = choice and picking and picking.found[choice.id]
    if not new then return end
    local from, before, oldScreen = picking.from, tree, screenId
    if not M.has(tree, from:id()) then screenId = from:screen():id() end
    wins[from:id()], wins[new:id()] = from, new
    if change(M.split(tree, from:id(), new:id(), picking.axis), before,
            true) then
        new:focus()
    else
        screenId = oldScreen
    end
end

local LAYER = {
    s = { keys = {
        v = { run = function() pick("v") end },
        h = { run = function() pick("h") end },
    } },
    E = { run = equalize, stay = true },
    x = { run = out },
    f = { run = zoom },
    F = { run = outMaximized },
    o = { run = cycle },
    [";"] = { run = back },
}
for _, d in ipairs({ "h", "j", "k", "l" }) do
    LAYER[d] = { run = function() go(d) end }
    LAYER[d:upper()] = { run = function() grow(d) end, stay = true }
    LAYER["M-" .. d] = { run = function() move(d) end, stay = true }
end

-- Round the focused member, as in scroll mode, else the screen. Redrawn after
-- every verb that stays, since resizing or swapping moves the member.
local function showBorder()
    local w = hs.window.focusedWindow()
    local f = (w and w:screen() or hs.screen.mainScreen()):fullFrame()
    local color = COLOR
    if w and M.has(tree, w:id()) then f = w:frame() end
    if w and w:id() == zoomed then color = ZOOMED end
    if border then border:delete() end
    border = hs.canvas.new(f)
    border[1] = {
        type = "rectangle",
        action = "stroke",
        strokeColor = color,
        strokeWidth = BORDER,
        roundedRectRadii = { xRadius = 10, yRadius = 10 },
        frame = { x = BORDER / 2, y = BORDER / 2, w = f.w - BORDER,
            h = f.h - BORDER },
    }
    border:level(hs.canvas.windowLevels.overlay)
    border:behaviorAsLabels({ "canJoinAllSpaces", "stationary" })
    border:clickActivating(false)
    border:canvasMouseEvents(false, false, false, false)
    border:show()
end

local function close()
    layer = nil
    tap:stop()
    if border then
        border:delete()
        border = nil
    end
end

local function open()
    if layer then return end
    layer = LAYER
    tap:start()
    showBorder()
end

-- The layer's letters by physical key (ANSI keycodes): hs.keycodes.map
-- follows the input source, and the layer must work in Russian too.
local LETTERS = { [4] = "h", [38] = "j", [40] = "k", [37] = "l", [1] = "s",
    [9] = "v", [7] = "x", [14] = "e", [3] = "f", [31] = "o", [41] = ";" }

-- "h", "H" with Shift, "M-h" with Alt; nil with Cmd or Ctrl, which no layer
-- key uses, so they leave like any unbound key.
local function keyName(e)
    local flags, key = e:getFlags(), LETTERS[e:getKeyCode()]
    if not key or flags.cmd or flags.ctrl then return nil end
    if flags.shift then key = key:upper() end
    if flags.alt then key = "M-" .. key end
    return key
end

-- Like a tmux key table: a bound key runs and leaves unless it stays, any
-- other key leaves and is swallowed. Verbs run after the tap returns, since
-- macOS disables a tap whose callback outlasts its timeout.
local function dispatch(e)
    if not layer then return false end
    local entry = layer[keyName(e)]
    if entry and entry.keys then
        layer = entry.keys
        return true
    end
    if not (entry and entry.stay) then close() end
    if entry then
        hs.timer.doAfter(0, function()
            entry.run()
            if layer then showBorder() end
        end)
    end
    return true
end

-- Is window `id` part of the layout? For slots, which leaves members' tiles
-- alone and counts the layout as one place for Alt+9.
function M.member(id)
    return M.has(tree, id)
end

-- The window pickers' mark for a member, Alt+Tab's and s v / s h's: a dot in
-- the layer border's colour.
local dot
function M.mark(id)
    if not M.has(tree, id) then return nil end
    dot = dot or picker.swatch(COLOR)
    return dot
end

-- Members back to their tiles, for when the usable area changes.
function M.refit()
    if tree then place() end
end

-- The layout to the screen its windows went to; map takes each screen id to
-- its successor, as displays.rotation builds it.
function M.rehome(map)
    local to = tree and map[screenId or hs.screen.mainScreen():id()]
    if not to then return end
    screenId = to
    save()
    place()
end

function M.bind(mods, key)
    local saved = hs.settings.get(STORE)
    if saved then
        tree, screenId = saved.tree, saved.screen
        for _, w in ipairs(hs.window.allWindows()) do
            if M.has(tree, w:id()) then wins[w:id()] = w end
        end
        for _, id in ipairs(M.ids(tree)) do
            if not wins[id] then drop(id) end
        end
    end
    chooser = hs.chooser.new(chosen)
    chooser:searchSubText(true)
    tap = hs.eventtap.new({ hs.eventtap.event.types.keyDown }, dispatch)
    watcher = hs.window.filter.new()
    watcher:subscribe(hs.window.filter.windowFocused, focused)
    watcher:subscribe(hs.window.filter.windowDestroyed, function(win)
        drop(win:id())
    end)
    screens = hs.screen.watcher.new(M.refit):start()
    local w = hs.window.focusedWindow()
    last = w and w:id()
    hs.hotkey.bind(mods, key, open)
end

return M
