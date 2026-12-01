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

return M
