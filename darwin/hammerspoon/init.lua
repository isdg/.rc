-- ============================================================
--                 HAMMERSPOON CONFIGURATION (isg)
-- ============================================================
-- Open source (MIT) Darwin automation in Lua. Config is tracked in
-- ~/.rc/darwin/hammerspoon and symlinked to ~/.hammerspoon (see bootstrap).
--
-- Feature: a Spotlight-style translation / dictionary popup on a hotkey.

-- Message port for the `hs` CLI (already on PATH via the homebrew cask). Without
-- this the binary is installed but inert — every call answers "can't access
-- Hammerspoon message port". Loading it makes `hs -c '<lua>'` evaluate in this
-- config, which is the only way to test a hotkey's effects without pressing it.
require("hs.ipc")

-- Auto-reload this config when any file in it changes (so editing is live).
-- Global on purpose: Lua collects a watcher nothing refers to, and it stops.
-- First on purpose: a module that fails to load must not stop the reload that
-- its fix needs.
configWatcher = hs.pathwatcher
    .new(hs.configdir, function(files)
        for _, f in ipairs(files) do
            if f:sub(-4) == ".lua" then
                hs.reload()
                return
            end
        end
    end)
    :start()

local translate = require("translate")

-- Hotkey: ⌘⌃T opens the popup. Change the mods/key here.
translate.bind({ "cmd", "ctrl" }, "t")

-- Auto-copy new screenshots (⌘⇧4 etc.) to the clipboard, keeping the file.
require("screenshot_clip").start()

-- Keyboard scrolling: ⌃⇧J enters scroll mode; then jk (up/down), du (half-page),
-- hl (left/right), hold to scroll smoothly, ⇧ for fast, esc/q/i to exit. Any app.
-- Entering warps the pointer onto the focused window (in Ghostty, onto the
-- focused tmux pane) so the keys scroll what you are looking at — see scroll.lua.
local scroll = require("scroll")
scroll.bind({ "ctrl", "shift" }, "j")

-- Window slots: ⌥1-8 focus (again = cycle that app), ⌥⇧1-8 pin focused window,
-- ⌥9 or ⌥; jumps to the previously focused window (again = back), ⌥- maximizes
-- the focused one (out of native fullscreen too).
-- Unpinned, 1-7 start as Ghostty · Safari · Telegram · Spotify · Finder ·
-- Slack · Preview.
require("slots").bind({ "alt" }, { "alt", "shift" }, {
    ["1"] = "com.mitchellh.ghostty",
    ["2"] = "com.apple.Safari",
    ["3"] = "ru.keepcoder.Telegram",
    ["4"] = "com.spotify.client",
    ["5"] = "com.apple.finder",
    ["6"] = "com.tinyspeck.slackmacgap",
    ["7"] = "com.apple.Preview",
})

-- Window layouts in tmux's grammar on Alt+W: s v puts a picked window beside
-- the focused one, s h below it; hjkl go, o cycles, ; goes back, HJKL move a
-- border, E evens, Alt+hjkl swap, x sends one out behind, F takes one out
-- maximized, f zooms one and f puts it back. Focusing a member raises the
-- whole layout; Alt+- zooms one, and moving to any member restores it.
require("splits").bind({ "alt" }, "w")

-- Alt+Tab lists every window on this Space, most recent first: type to filter
-- by title or app, Enter focuses, Alt+Tab again or Escape closes. Windows in
-- the splits layout carry a dot in the Alt+W border's colour. Alt+Shift+Tab
-- is the same list for the front app's windows only.
local picker = require("picker")
local mark = require("splits").mark
picker.bind({ "alt" }, "tab", mark)
picker.bind({ "alt", "shift" }, "tab", mark, picker.frontApp)

-- Alt+J labels every clickable element of the window, Homerow-style: type a
-- label to press it; any other key leaves. Off in Ghostty, whose fzf and
-- tmux take Alt+J.
require("hints").bind({ "alt" }, "j", { "com.mitchellh.ghostty" })

-- ⌥0 toggles the menu bar between pinned and auto-hidden. Synthetic ⌃F2 can't do
-- it (Darwin ignores posted events for its shortcuts), so flip the setting.
require("menubar").bind({ "alt" }, "0")

-- Alt+S sends every window to the other display, and again sends them back;
-- with three or more they rotate left to right. Alt+Shift+S gathers every
-- window on the focused one's display. The Alt+W layout goes along.
require("displays").bind({ "alt" }, { "alt", "shift" }, "s")

-- Ctrl+Cmd+L locks behind a screen saver that shows the screen as it was
-- left, so locked and unlocked look the same until a key is pressed. The
-- exposure cancels the saver's dimming, tuned by eye on an LG HDR 4K.
require("lockmirror").bind({ "ctrl", "cmd" }, "l", { exposure = 0.3 })

hs.alert.show("Hammerspoon: config loaded (⌘⌃T translate · ⌃⇧J scroll"
    .. " · ⌥1-8 slots · ⌥9 ⌥; last · ⌥- max · ⌥W splits · ⌥Tab windows"
    .. " · ⌥⇧Tab app windows · ⌥J hints · ⌥0 menu bar · ⌥S ⌥⇧S displays"
    .. " · ⌃⌘L lock · 📋 screenshots)")
