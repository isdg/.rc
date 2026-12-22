-- ============================================================
--  hints — Homerow-style click labels: Alt+J, then a label
-- ============================================================
-- Labels every clickable element of the focused window, found through the
-- accessibility tree; typing a label presses its element.

local M = {}

-- Pure functions first: no `hs` here, so hints_test.sh runs them headless.

-- n distinct labels over `chars`, all of one length so none is a prefix of
-- another: one letter while those suffice, then two, and so on.
function M.labels(n, chars)
    local k, len = #chars, 1
    while k ^ len < n do len = len + 1 end
    local out = {}
    for i = 0, n - 1 do
        local s, v = "", i
        for _ = 1, len do
            local d = v % k
            s = chars:sub(d + 1, d + 1) .. s
            v = math.floor(v / k)
        end
        out[#out + 1] = s
    end
    return out
end

-- The overlap of rects a and b, or nil when they don't meet.
function M.cut(a, b)
    local x, y = math.max(a.x, b.x), math.max(a.y, b.y)
    local w = math.min(a.x + a.w, b.x + b.w) - x
    local h = math.min(a.y + a.h, b.y + b.h) - y
    if w <= 0 or h <= 0 then return nil end
    return { x = x, y = y, w = w, h = h }
end

local CLICKABLE = { AXButton = true, AXLink = true, AXCheckBox = true,
    AXRadioButton = true, AXPopUpButton = true, AXMenuButton = true,
    AXComboBox = true, AXTextField = true, AXTextArea = true,
    AXDisclosureTriangle = true }

-- Web content keeps to CLICKABLE, since a web table's rows hold its links.
-- Native views add rows (sidebars, lists) and whatever opens or presses,
-- like Finder's icons; actions() goes last, being a round trip to the app.
function M.target(role, web, actions)
    if CLICKABLE[role] then return true end
    if web then return false end
    if role == "AXRow" then return true end
    for _, a in ipairs(actions() or {}) do
        if a == "AXPress" or a == "AXOpen" then return true end
    end
    return false
end

local CHARS = "fjdkslaghrueiwoqptyvmcnxbz"

-- Letters by physical key (ANSI keycodes), as in splits.lua, so labels
-- work in Russian too.
local KEYS = { [0] = "a", [11] = "b", [8] = "c", [2] = "d", [14] = "e",
    [3] = "f", [5] = "g", [4] = "h", [34] = "i", [38] = "j", [40] = "k",
    [37] = "l", [46] = "m", [45] = "n", [31] = "o", [35] = "p", [12] = "q",
    [15] = "r", [1] = "s", [17] = "t", [32] = "u", [9] = "v", [13] = "w",
    [7] = "x", [16] = "y", [6] = "z" }
local DELETE = 51

local TYPING = { AXComboBox = true, AXTextField = true, AXTextArea = true }
local LEAF = { AXStaticText = true, AXImage = true, AXScrollBar = true,
    AXSplitter = true }

local SIZE = 12
local FILL = { white = 0.08, alpha = 0.9 }
local INK = { white = 1 }

local tap, hotkey, watcher, canvas, screen, targets, typed

-- Clickable elements under `el` that show inside `clip`, with the part that
-- shows. Subtrees outside it are skipped: off-screen web content is most of
-- a page, and every attribute read is a round trip to the app.
local function collect(el, clip, out, web)
    local role, f = el:attributeValue("AXRole"), el:attributeValue("AXFrame")
    web = web or role == "AXWebArea"
    if f and f.w > 0 and f.h > 0 then
        local seen = M.cut(f, clip)
        if not seen then return out end
        if M.target(role, web, function() return el:actionNames() end) then
            out[#out + 1] = { el = el, role = role, rect = seen }
            return out
        end
        if role == "AXScrollArea" then clip = seen end
    end
    if LEAF[role] then return out end
    for _, child in ipairs(el:attributeValue("AXChildren") or {}) do
        collect(child, clip, out, web)
    end
    return out
end

-- The labels still matching what was typed, minus the typed part.
local function draw()
    local els = {}
    for _, t in ipairs(targets) do
        if t.label:sub(1, #typed) == typed then
            local text = t.label:sub(#typed + 1)
            local w, h = #text * SIZE * 0.6 + 8, SIZE + 6
            local x = t.rect.x - screen.x
            local y = t.rect.y - screen.y + (t.rect.h - h) / 2
            els[#els + 1] = { type = "rectangle", action = "fill",
                fillColor = FILL, roundedRectRadii = { xRadius = 3,
                yRadius = 3 }, frame = { x = x, y = y, w = w, h = h } }
            els[#els + 1] = { type = "text", text = text,
                textFont = "Menlo-Bold", textSize = SIZE, textColor = INK,
                textAlignment = "center",
                frame = { x = x, y = y + 2, w = w, h = h } }
        end
    end
    canvas:replaceElements(els)
end

local function close()
    tap:stop()
    canvas:delete()
    canvas, targets = nil, nil
end

-- The tap starts before the walk, so labels typed while it runs wait for it
-- instead of reaching the app.
local function open()
    local win = hs.window.focusedWindow()
    if targets or not win then return end
    screen = win:screen():fullFrame()
    local clip = M.cut(win:frame(), screen)
    if not clip then return end
    tap:start()
    targets = collect(hs.axuielement.windowElement(win), clip, {})
    if #targets == 0 then
        tap:stop()
        targets = nil
        return
    end
    for i, label in ipairs(M.labels(#targets, CHARS)) do
        targets[i].label = label
    end
    typed = ""
    canvas = hs.canvas.new(screen)
    canvas:level(hs.canvas.windowLevels.overlay)
    canvas:behaviorAsLabels({ "canJoinAllSpaces", "stationary" })
    canvas:clickActivating(false)
    canvas:canvasMouseEvents(false, false, false, false)
    draw()
    canvas:show()
end

-- Text fields take focus; the rest take AXPress. Either way a refusal falls
-- back to a real click on the part that shows.
local function press(t)
    local done
    if TYPING[t.role] then
        done = t.el:setAttributeValue("AXFocused", true)
    else
        done = t.el:performAction("AXPress")
    end
    if not done then
        hs.eventtap.leftClick({ x = t.rect.x + t.rect.w / 2,
            y = t.rect.y + t.rect.h / 2 })
    end
end

-- As in the splits layer: a label letter narrows, Delete takes one back, and
-- any other key leaves, swallowed. The press runs after the tap returns,
-- since macOS disables a tap whose callback outlasts its timeout.
local function dispatch(e)
    if not targets then return false end
    local flags, code = e:getFlags(), e:getKeyCode()
    if code == DELETE and typed ~= "" then
        typed = typed:sub(1, -2)
        draw()
        return true
    end
    local key = not (flags.cmd or flags.ctrl or flags.alt) and KEYS[code]
    if key then
        local want, narrows = typed .. key, false
        for _, t in ipairs(targets) do
            if t.label == want then
                close()
                hs.timer.doAfter(0, function() press(t) end)
                return true
            end
            narrows = narrows or t.label:sub(1, #want) == want
        end
        if narrows then
            typed = want
            draw()
            return true
        end
    end
    close()
    return true
end

-- The hotkey is off while one of `skip` is in front, so the key stays free
-- there: Alt+J is a jump in the terminal's fzf and tmux.
function M.bind(mods, key, skip)
    local off = {}
    for _, id in ipairs(skip) do off[id] = true end
    tap = hs.eventtap.new({ hs.eventtap.event.types.keyDown }, dispatch)
    hotkey = hs.hotkey.new(mods, key, open)
    local function follow(app)
        if targets then close() end
        if app and not off[app:bundleID()] then
            hotkey:enable()
        else
            hotkey:disable()
        end
    end
    watcher = hs.application.watcher.new(function(_, event, app)
        if event == hs.application.watcher.activated then follow(app) end
    end):start()
    follow(hs.application.frontmostApplication())
end

return M
