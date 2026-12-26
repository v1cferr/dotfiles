-- Touchpad gestures, only where the host names a touchpad (my.touchpad.device): niri's map, since the
-- tape is horizontal too. Comments feed SUPER+H, like keybinds.lua's: docs/notes/desktop/touchpad.md
local ok_T, T = pcall(dofile, os.getenv("HOME") .. "/.config/theme/touchpad.lua")
if not ok_T or type(T) ~= "table" or not T.device then return end

local tape = dofile(os.getenv("HOME") .. "/.config/hypr/lua/tape.lua")

-- A plain function runs ONCE, when the fingers lift.
local function center() hl.dispatch(hl.dsp.exec_cmd("qs ipc call notif toggle")) end

-- Workspaces slide the way the fingers go; the desk keeps appearance.lua's horizontal slide.
hl.animation({ leaf = "workspaces", enabled = true, speed = 2, spring = "settle", style = "slidefadevert 8%" })

-- One gesture per line, the comment at its end: the cheatsheet's parser reads this shape.
hl.gesture({ fingers = 3, direction = "horizontal", action = "scroll_move" }) -- walk the tape, following the fingers
hl.gesture({ fingers = 3, direction = "vertical", action = "workspace" })     -- previous/next workspace
hl.gesture({ fingers = 4, direction = "down", action = center })              -- the NixOS Center (toggle)
hl.gesture({ fingers = 4, direction = "up", action = tape.toggle_all })       -- see the whole tape, or back to 1 window per screen
-- "pinch" and not pinchin/pinchout, whose names are swapped upstream.
hl.gesture({ fingers = 3, direction = "pinch", action = "fullscreen" })       -- fullscreen (toggle)
-- ALT and not SUPER: letting go of SUPER after the pinch sometimes opened the Center (its own bind).
hl.gesture({ fingers = 2, direction = "pinch", mods = "ALT", action = "cursor_zoom", mode = "live" }) -- magnifier around the cursor
