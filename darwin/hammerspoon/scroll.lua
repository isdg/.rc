-- ============================================================
--  scroll.lua — Homerow-style keyboard scrolling, any Darwin GUI app
-- ============================================================
-- Enter "scroll mode" with a hotkey, then use bare vim keys to scroll; esc/q/i
-- exits. Scrolling uses synthetic scroll-wheel events (hs.eventtap), which the
-- OS routes to whatever is under the mouse pointer — the same universal
-- mechanism Homerow uses, so it works in EVERY GUI app that takes a scroll
-- wheel (native, browser, Electron, Finder, …). Hold a key to scroll smoothly;
-- release to stop. Hold SHIFT for fast.
--
-- Mechanism: while active, one eventtap tracks which direction keys are down
-- (by physical keycode, so Shift doesn't change matching) and a single ~60fps
-- ticker posts the scroll. Two pacings, because the two kinds of target measure
-- scrolling in different units — lines in a terminal, pixels everywhere else;
-- see the tunables. A colored border around the focused window's screen, or
-- around the window in a splits layout, is the mode indicator (like Homerow),
-- click/scroll-through so it never eats events.

local M = {}

local splits = require("splits")

-- Tunables -----------------------------------------------------------------
-- Pixel apps: a per-frame offset, and SHIFT posts the frame's scroll several
-- times over. Magnitude and event count both register here, so either works.
local STEP = 12          -- px/frame for j/k/h/l (base pace)
local PAGE = 30          -- px/frame for d/u (brisk dash)
local FASTMUL = 6        -- hold SHIFT: post this many events/frame

-- Terminals: a rate in LINES PER SECOND. Two things force the separate set.
-- One, a terminal discards the pixel magnitude — one event is one notch however
-- big it claims to be — but it does honour the count on a line-unit event, so
-- N lines go in ONE event rather than N events. Two, per-frame counts are
-- useless as a knob at 60fps: the smallest possible step, 1 line/frame, is 60
-- lines a second, which overshoots a screen before you can lift the key. Rates
-- are the number worth reasoning about; tick() carries the fractional remainder
-- between frames so a slow rate still comes out smooth instead of stepping.
local LINE_RATE = 22      -- lines/second in a terminal, holding a key
local LINE_RATE_PAGE = 55 -- ... for d/u
local LINEMUL = 3         -- ... multiplier while SHIFT is held
local INTERVAL = 1 / 60  -- ~60 fps
local BORDER = 5         -- indicator border thickness (px)
local COLOR = { red = 0.55, green = 0.45, blue = 1.0, alpha = 0.95 } -- accent
-- --------------------------------------------------------------------------

-- Direction key -> { dx, dy, isPage }. Negative dy scrolls down.
local DIRS = {
    j = { 0, -1, false }, -- down
    k = { 0, 1, false },  -- up
    h = { 1, 0, false },  -- left
    l = { -1, 0, false }, -- right
    d = { 0, -1, true },  -- half-page down
    u = { 0, 1, true },   -- half-page up
}

local mode          -- hs.hotkey.modal used only to ENTER + exit the mode
local tap           -- eventtap tracking held direction keys while active
local ticker        -- the ~60fps scroll pump
local held = {}     -- direction-key name -> true while down
local border        -- hs.canvas indicator
local savedPos      -- pointer position to put back on exit
local lineMode      -- true while the target scrolls by lines (a terminal)
local lineDebt = {} -- direction -> fractional line carried to the next frame
local aiming        -- the tmux lookup in flight, nil once the pointer is set
local aimTimer      -- gives up on that lookup
local shiftHeld     -- Shift state, tracked from the tap's own flagsChanged

-- Aiming the pointer ---------------------------------------------------------
-- Scroll events land on whatever is under the POINTER, which made this mode a
-- coin flip: it scrolled whichever window the mouse happened to be parked over,
-- and nothing at all when the mouse sat on another screen. Worse inside tmux,
-- where the pointer picks the *pane* — so in a split it scrolled a neighbour
-- rather than the pane being typed in. Entering the mode now warps the pointer
-- onto the focused window first, and in Ghostty onto the focused tmux pane, so
-- the keys always drive what is actually being looked at. Restored on exit.

local GHOSTTY = "com.mitchellh.ghostty"
local tmuxBin  -- false once we know there is none; nil until first look

local function tmux()
    if tmuxBin == nil then
        tmuxBin = false
        for _, p in ipairs({ "/opt/homebrew/bin/tmux", "/usr/local/bin/tmux" }) do
            if hs.fs.attributes(p) then tmuxBin = p break end
        end
    end
    return tmuxBin
end

-- Which server to ask. NOT the default socket: Hammerspoon is launched by
-- LaunchServices, not from a pane, so it has no $TMUX to inherit and a bare
-- `tmux` resolves to `-L default` — while the terminal actually being looked at
-- here runs `tmux -L misc`. Asking the wrong server is silent and plausible: it
-- answers with a real pane rect, just one belonging to another window.
-- So pick by attachment. A socket with an attached client is a terminal someone
-- is sitting in front of, and the most recently active of those is the front
-- window. Sockets with no client (stale servers, the -L probe leftovers of a
-- debugging session) print nothing and drop out. All are asked at once: one
-- after another, some 25 stale sockets took 0.2 s.
-- window_* rather than client_*: the grid without the status row, which
-- paneCells() adds back.
local LOOKUP = [[
    for s in "${TMUX_TMPDIR:-/tmp}"/tmux-$(id -u)/*; do
        [ -S "$s" ] && "$0" -S "$s" list-clients -F "$1" 2>/dev/null &
    done | sort -rn | head -1
]]
local FORMAT = "#{client_activity} #{pane_left} #{pane_top} #{pane_width} " ..
    "#{pane_height} #{window_width} #{window_height} #{status}"
local AIM_TIMEOUT = 0.5 -- a hung tmux server must not hold the keys

-- Repo root, from ~/.hammerspoon's own symlink target — the trick .tmux.conf
-- uses to find the same root. Resolved rather than joined with "..": open(2)
-- would expand the link first and land correctly, but a *lexical* join yields
-- ~/ghostty, which exists on this machine as an unrelated Ghostty checkout. A
-- wrong answer that reads like a right one is worth the four extra lines.
local function repoDir()
    local link = hs.fs.symlinkAttributes(hs.configdir, "target") or hs.configdir
    return (link:gsub("/darwin/hammerspoon/?$", "")) .. "/"
end

-- Ghostty insets its grid by window-padding-{x,y}, so the window frame is NOT
-- the terminal grid. That inset is not a rounding detail here: padding.sh
-- writes window-padding-x for the `wx` alias and it runs to hundreds of
-- points — a quarter of the window on each side — so treating the frame as
-- the grid would aim the pointer outside the terminal entirely. `wy` writes
-- window-padding-y the same way.
local function ghosttyPadding()
    local dir = repoDir() .. "ghostty/"
    local px, py = 0, 0
    local files = { "config", "width-active.conf", "height-active.conf" }
    for _, name in ipairs(files) do
        local f = io.open(dir .. name)
        if f then
            for line in f:lines() do
                px = tonumber(line:match("^%s*window%-padding%-x%s*=%s*(%d+)")) or px
                py = tonumber(line:match("^%s*window%-padding%-y%s*=%s*(%d+)")) or py
            end
            f:close()
        end
    end
    return px, py
end

-- Active pane rect and the whole grid, in cells, from a LOOKUP line. status is
-- a row the window does not cover, so add it back to get the client's row count
-- (status-position is tmux's default bottom, so pane_top still counts from the
-- top of the terminal either way).
function M.paneCells(out)
    local l, t, w, h, gw, gh, status =
        out:match("^%d+ (%d+) (%d+) (%d+) (%d+) (%d+) (%d+) (%a+)")
    if not l then return nil end
    local rows = tonumber(gh) + (status == "on" and 1 or 0)
    return tonumber(l), tonumber(t), tonumber(w), tonumber(h), tonumber(gw), rows
end

-- A posted mouseMoved, not a bare warp: the warp moves the cursor silently, and
-- Ghostty reports a wheel at the last position it saw MOVE to, so tmux scrolled
-- whichever pane the pointer had been over before the jump.
local function moveTo(p)
    hs.eventtap.event.newMouseEvent(hs.eventtap.event.types.mouseMoved, p):post()
end

local function paneCentre(f, out)
    local l, t, w, h, cols, rows = M.paneCells(out)
    if not l then return nil end
    local px, py = ghosttyPadding()
    -- Cell size from the padded content box. cols = floor(usable/cell),
    -- so usable/cols overshoots by under one cell; harmless when the aim
    -- point is the pane's CENTRE, which leaves half a pane of slack.
    local cw, ch = (f.w - 2 * px) / cols, (f.h - 2 * py) / rows
    return { x = f.x + px + (l + w / 2) * cw, y = f.y + py + (t + h / 2) * ch }
end

local function cancelAim()
    if aimTimer then aimTimer:stop() aimTimer = nil end
    local task = aiming
    aiming = nil
    if task then task:terminate() end
end

-- The tmux lookup runs beside the mode, never in front of it: the border and
-- the keys are live at once, and tick() holds the scroll until the aim lands.
local function warpToFocus(win)
    lineMode = false
    if not win then return end
    savedPos = hs.mouse.absolutePosition()
    local f = win:frame()
    local centre = { x = f.x + f.w / 2, y = f.y + f.h / 2 }

    local app = win:application()
    lineMode = app and app:bundleID() == GHOSTTY
    local bin = lineMode and tmux()
    if not bin then return moveTo(centre) end

    local task
    task = hs.task.new("/bin/sh", function(_, out)
        if aiming ~= task then return end -- left the mode, or timed out
        aiming = nil
        cancelAim()
        moveTo(paneCentre(f, out) or centre)
    end, { "-c", LOOKUP, bin, FORMAT })
    aiming = task
    if not task:start() then
        aiming = nil
        return moveTo(centre)
    end
    aimTimer = hs.timer.doAfter(AIM_TIMEOUT, function()
        cancelAim()
        moveTo(centre)
    end)
end

local function restorePointer()
    if savedPos then moveTo(savedPos) savedPos = nil end
end

local function scroll(dx, dy)
    -- offsets are {horizontal, vertical}; negative vertical scrolls down.
    hs.eventtap.event.newScrollEvent({ dx, dy }, {}, "pixel"):post()
end

-- One frame: for each held direction post its scroll. Two pacings, because the
-- two kinds of target measure scrolling differently — lines in a terminal (see
-- LINE_RATE above), pixels everywhere else. Shift is "fast" in both.
local function tick()
    if aiming then return end
    local fast = shiftHeld
    for name in pairs(held) do
        local d = DIRS[name]
        if lineMode then
            local rate = (d[3] and LINE_RATE_PAGE or LINE_RATE) * (fast and LINEMUL or 1)
            local owed = (lineDebt[name] or 0) + rate * INTERVAL
            local n = math.floor(owed)
            lineDebt[name] = owed - n -- keep the remainder; it is most of a slow rate
            if n > 0 then
                hs.eventtap.event.newScrollEvent({ d[1] * n, d[2] * n }, {}, "line"):post()
            end
        else
            local base = d[3] and PAGE or STEP
            for _ = 1, (fast and FASTMUL or 1) do
                scroll(d[1] * base, d[2] * base)
            end
        end
    end
end

-- Border indicator on the focused window's screen, or on a splits member's
-- own frame, since the screen's would not say which tile scrolls. No mouse
-- callbacks, so it lets scroll events fall through to the app.
local function showBorder(win)
    local screen = win and win:screen() or hs.mouse.getCurrentScreen()
        or hs.screen.mainScreen()
    local f = screen:fullFrame()
    if win and splits.member(win:id()) then f = win:frame() end
    border = hs.canvas.new(f)
    border[1] = {
        type = "rectangle",
        action = "stroke",
        strokeColor = COLOR,
        strokeWidth = BORDER,
        roundedRectRadii = { xRadius = 10, yRadius = 10 },
        frame = { x = BORDER / 2, y = BORDER / 2, w = f.w - BORDER, h = f.h - BORDER },
    }
    border:level(hs.canvas.windowLevels.overlay)
    border:behaviorAsLabels({ "canJoinAllSpaces", "stationary" })
    border:clickActivating(false)
    border:canvasMouseEvents(false, false, false, false)
    border:show()
end

local function hideBorder()
    if border then border:delete(); border = nil end
end

local function start()
    held = {}
    lineDebt = {}
    shiftHeld = false
    -- flagsChanged is in the list for Shift alone: it is the ONLY event a bare
    -- modifier generates, so without it the tap never learns Shift went down
    -- while a direction key is already held — which is exactly how it is used,
    -- press j, then lean on Shift to go faster. Reading the flags off the events
    -- the tap already receives also beats asking the keyboard separately, which
    -- answers for the last event the system processed and can lag a frame.
    tap = hs.eventtap.new(
        { hs.eventtap.event.types.keyDown,
          hs.eventtap.event.types.keyUp,
          hs.eventtap.event.types.flagsChanged },
        function(e)
            shiftHeld = e:getFlags().shift and true or false
            if e:getType() == hs.eventtap.event.types.flagsChanged then
                return false -- never swallow a modifier
            end
            local name = hs.keycodes.map[e:getKeyCode()] -- physical key, Shift-agnostic
            if name and DIRS[name] then
                held[name] = (e:getType() == hs.eventtap.event.types.keyDown) or nil
                return true -- swallow direction keys so they don't type
            end
            return false -- pass everything else through (esc/q/i handled by modal)
        end)
    tap:start()
    local win = hs.window.frontmostWindow()
    showBorder(win)
    warpToFocus(win)
    ticker = hs.timer.doEvery(INTERVAL, tick)
end

local function stop()
    if tap then tap:stop(); tap = nil end
    if ticker then ticker:stop(); ticker = nil end
    held = {}
    cancelAim()
    hideBorder()
    restorePointer()
end

-- Set up scroll mode, entered via mods+key. Mirrors translate.bind's shape.
function M.bind(mods, key)
    mode = hs.hotkey.modal.new(mods, key)
    for _, k in ipairs({ "escape", "q", "i" }) do
        mode:bind({}, k, function() mode:exit() end)
    end
    function mode:entered() start() end
    function mode:exited() stop() end
    return M
end

return M
