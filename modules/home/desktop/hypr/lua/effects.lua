-- Blur and shadow, in a file of their own because battery-effects (../../battery-effects.nix) runs it
-- again on every plug and unplug. Its mark turns both off: docs/notes/desktop/theme.md
local C = dofile(os.getenv("HOME") .. "/.config/theme/hypr-colors.lua")

local mark = io.open((os.getenv("XDG_RUNTIME_DIR") or "") .. "/hypr-plain", "r")
local on = mark == nil -- no mark: AC, or a host without the unit
if mark then mark:close() end

hl.config({
  decoration = {
    shadow = {
      enabled = on,
      range = 6,
      render_power = 3,
      color = "rgba(" .. C.shadow .. "ee)",
    },
    blur = {
      enabled = on,
      size = 6,
      passes = 2,
      noise = 0.01,
      contrast = 0.9,
      brightness = 0.8,
      new_optimizations = true,
      vibrancy = 0.2,
    },
  },
})
