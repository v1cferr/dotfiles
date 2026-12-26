-- Hyprland's modular entrypoint (Lua 0.55): it ONLY loads the modules, IN ORDER, and `hl` stays
-- visible inside each one. Hot-reloaded from the repo: docs/notes/desktop/hypr.md
local dir = os.getenv("HOME") .. "/.config/hypr/lua/"
for _, mod in ipairs({
  "environment", -- hl.env: the cursor, the Qt theme, the Wayland platform
  "monitors",    -- hl.monitor plus hl.workspace_rule (my.monitors' connectors, ws 1 to 8)
  "glass",       -- HyprGlass, only when my.hypr.hyprglass names it; before appearance, which reads it
  "appearance",  -- general/decoration/animations: borders, blur, shadow, curves
  "input",       -- the ABNT2 keyboard plus the mouse (flat accel, numlock)
  "autostart",   -- hl.on("hyprland.start"): systemd, quickshell, clipboard
  "rules",       -- hl.window_rule: opacity, PiP, Hearthstone, Flameshot
  "vault",       -- sensitive apps hide on session lock; the Quickshell prompt brings them back
  "keybinds",    -- every hl.bind
  "gestures",    -- hl.gesture, only on a host with a touchpad
}) do
  dofile(dir .. mod .. ".lua")
end
