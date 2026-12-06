-- Window rules, ported from the Arch window-rules.conf.
-- The Flameshot v14 rule is the subtle one: docs/notes/desktop/hypr.md

hl.window_rule({ match = { class = ".*" }, opacity = "0.98 0.96" })
-- clear-gradient: kitty's background_opacity (kitty.nix) is its ONLY reduction, so its text stays at
-- 100% instead of being dimmed again by the 0.98 above. The composite: docs/notes/desktop/theme.md
local C = dofile(os.getenv("HOME") .. "/.config/theme/hypr-colors.lua")
if C.glass == "clear-gradient" then
  hl.window_rule({ match = { class = "^(kitty)$" }, opacity = "1.0 override 1.0 override" })
end
-- A subtle transparency on everything (0.98 active / 0.96 inactive), then maximize suppressed,
-- which behaves better under tiling.
hl.window_rule({ match = { class = ".*" }, suppress_event = "maximize" })
-- The XWayland drag fix: classless floating windows that steal focus.
hl.window_rule({
  match = { class = "^$", title = "^$", xwayland = 1, float = 1, fullscreen = 0 },
  suppress_event = "activate activatefocus",
})
-- xembedsniproxy (quickshell.nix) keeps one 32x32 X11 container per embedded tray icon and asks
-- for opacity 0, which Hyprland ignores, so Battle.net's icon left a black square on screen. The
-- window has no class or title, so it is tagged by its owning process and the tag hides it.
local XEMBED_TAG = "xembed_proxy"
local function tag_xembed(w)
  if not w or not w.xwayland or (w.class or "") ~= "" then
    return
  end
  local f = io.open("/proc/" .. tostring(w.pid) .. "/comm")
  if not f then
    return
  end
  local comm = f:read("l") or ""
  f:close()
  -- Nix's Qt wrapper runs it as `.xembedsniproxy-wrapped`, and comm keeps only 15 chars of that.
  if comm:find("xembedsniproxy", 1, true) then
    hl.dispatch(hl.dsp.window.tag({ tag = "+" .. XEMBED_TAG, window = "address:" .. w.address }))
  end
end
hl.on("window.open", tag_xembed)
for _, w in ipairs(hl.get_windows()) do
  tag_xembed(w)
end
hl.window_rule({
  name = "xembed-proxy-container",
  match = { tag = XEMBED_TAG },

  opacity = "0.0 override 0.0 override",
  no_focus = true,
  no_initial_focus = true,
  no_anim = true,
  no_blur = true,
  no_shadow = true,
  border_size = 0,
  rounding = 0,
})
-- Every modal dialog opens centered, in any app: XWayland ones are otherwise born where the client
-- asks, like VS Code's open-link dialog (class `Code`) landing half off screen at the top edge.
hl.window_rule({ match = { modal = true }, center = true })
-- The portal's file chooser (Open Folder, Save As) asked for the whole monitor, 2568x1422 on a
-- 1440p panel, so it read as a window covering everything instead of a dialog.
hl.window_rule({
  match = { class = "^(Xdg-desktop-portal-gtk)$" },
  float = true,
  size = "monitor_w*0.6 monitor_h*0.7",
  center = true,
})
-- Picture-in-Picture (a detached video) always 100% opaque.
hl.window_rule({ match = { title = "^(Picture-in-Picture)$" }, opacity = "1.0" })
-- Hearthstone: off screen the game CRAWLS to 1 fps and its render AND audio only catch up when the
-- workspace comes back, because an invisible surface gets no frame callback. render_unfocused keeps
-- it drawing at misc.render_unfocused_fps. Measured: docs/notes/desktop/hypr.md
hl.window_rule({ match = { class = "^(hearthstone\\.exe)$" }, render_unfocused = true })
-- Any FULLSCREEN game keeps the cursor on its own monitor: Wine/Bottles (`*.exe`), Proton
-- (`steam_app_N`) and gamescope. Windowed and the launchers stay free, the LG is one flick away.
hl.window_rule({
  match = { class = "^(.*\\.exe|steam_app_\\d+|gamescope)$", fullscreen = true },
  confine_pointer = true,
  -- Frames go out the moment they are done instead of on the next vblank: the input lag a
  -- compositor adds, gone. It only tears with the game alone on its monitor, VRR (misc.vrr) still
  -- covers the range below 180/144 Hz. docs/notes/desktop/hypr.md
  immediate = true,
})

-- The Gaming profile while ANY game window is open, gamemoderun or not: the same set as the rule
-- above, as a Lua test, since window queries match a class exactly. docs/notes/hardware/power.md
local function is_game(class)
  class = (class or ""):lower()
  if class == "battle.net.exe" then
    return false -- a launcher left open would hold Gaming for hours
  end
  return class:match("%.exe$") ~= nil or class:match("^steam_app_%d+$") ~= nil or class == "gamescope"
end
local gaming = nil -- unknown after a reload, so the first check always says it
local game_pids = nil
local function sync_game_hold()
  local pids = {}
  for _, w in ipairs(hl.get_windows()) do
    if w.mapped and is_game(w.class) then
      table.insert(pids, tostring(w.pid))
    end
  end
  local any = #pids > 0
  -- The game fence (modules/nixos/gaming/game-fence.nix) spares the scopes of these PIDs.
  local list = table.concat(pids, " ")
  if list ~= game_pids then
    game_pids = list
    hl.exec_cmd("printf '%s\\n' " .. list .. ' > "$XDG_RUNTIME_DIR/game-pids"')
  end
  if any ~= gaming then
    gaming = any
    hl.exec_cmd("systemctl --user " .. (any and "start" or "stop") .. " game-performance.service")
  end
end
for _, event in ipairs({ "window.open", "window.class", "window.destroy" }) do
  hl.on(event, sync_game_hold)
end
sync_game_hold()

-- Flameshot v14: the overlay ASKS for fullscreen and suppressing it left it 17 px low, under the
-- bar's reserved area. float plus center is for the PICKER only. Every flag: docs/notes/desktop/hypr.md
hl.window_rule({
  name = "flameshot-v14-overlay",
  match = { title = "^flameshot$" },

  no_anim = true,
  float = true,
  center = true,
  pin = false,
  opacity = "1.0 override 1.0 override",
  no_blur = true,
  no_shadow = true,
  rounding = 0,
})

-- Live Captions: a caption strip floating at the bottom center, on every workspace, never taking
-- focus when it opens. Only the main window: its settings share the class. docs/notes/apps/livecaptions.md
hl.window_rule({
  name = "livecaptions-strip",
  match = { class = "^(net\\.sapples\\.LiveCaptions)$", title = "^(Live Captions)$" },

  float = true,
  pin = true,
  no_initial_focus = true,
  -- The size is pinned because the window is born larger and shrinks AFTER the rule, which
  -- left the strip off center. 1030x110 = its own two lines at the default font.
  size = "1030 110",
  move = "(monitor_w-1030)*0.5 monitor_h-170",
})

-- Vicinae's layer surface: a fade and NO movement (150 ms in, 100 ms out). Pinned here so a later
-- `layers` style cannot zoom the launcher; the measurements: docs/notes/desktop/motion.md
hl.layer_rule({ match = { namespace = "^vicinae$" }, animation = "fade" })
