-- Window rules, ported from the Arch window-rules.conf.
-- The Flameshot v14 rule is the subtle one: docs/notes/desktop/hypr.md

local C = dofile(os.getenv("HOME") .. "/.config/theme/hypr-colors.lua")
if C.glass ~= "liquid" then
  hl.window_rule({ match = { class = ".*" }, opacity = "0.98 0.96" })
else
  -- liquid: EVERY app is glass. The ones that cannot paint their own background (Electron and the
  -- rest) take the window opacity `appOther`, back to opaque in fullscreen; the ones that do
  -- (my.theme.appAlpha), and video, are exempt below. docs/notes/desktop/theme.md
  if C.appOther then -- absent from a hypr-colors.lua older than the token
    local o = tostring(C.appOther)
    hl.window_rule({ match = { class = ".*" }, opacity = o .. " " .. o .. " 1.0" })
  end
  hl.window_rule({
    match = {
      class = "^(kitty|zen-beta|dev\\.zed\\.Zed|org\\.kde\\..*|dolphin|ark|filelight|partitionmanager"
        .. "|qbittorrent|kvantummanager|qt[56]ct|recoll|org\\.pulseaudio\\.pavucontrol|\\.virt-manager-wrapped"
        .. "|net\\.sapples\\.LiveCaptions|blueman-.*|xdg-desktop-portal-.*|mpv|umpv"
        .. "|com\\.moonlight_stream\\.Moonlight|scrcpy|steam_app_.*)$",
    },
    opacity = "1.0 override 1.0 override 1.0 override",
  })
end
-- clear-gradient: kitty's background_opacity (kitty.nix) is its ONLY reduction, so its text stays at
-- 100% instead of being dimmed again by the 0.98 above. The composite: docs/notes/desktop/theme.md
if C.glass == "clear-gradient" then
  hl.window_rule({ match = { class = "^(kitty)$" }, opacity = "1.0 override 1.0 override" })
end
-- Maximize suppressed, which behaves better under tiling.
hl.window_rule({ match = { class = ".*" }, suppress_event = "maximize" })
-- The XWayland drag fix: classless floating windows that steal focus.
hl.window_rule({
  match = { class = "^$", title = "^$", xwayland = 1, float = 1, fullscreen = 0 },
  suppress_event = "activate activatefocus",
})
-- xembedsniproxy (quickshell.nix) keeps one 32x32 X11 container per embedded tray icon and asks
-- for opacity 0, which Hyprland ignores, so Battle.net's icon left a black square on screen.
-- Plasma 6.8 (NixOS 26.11) gives the window the class `xembedsniproxy`; before it had none.
hl.window_rule({
  name = "xembed-proxy-container",
  match = { class = "^xembedsniproxy$", xwayland = 1 },

  opacity = "0.0 override 0.0 override",
  no_focus = true,
  no_initial_focus = true,
  no_anim = true,
  no_blur = true,
  no_shadow = true,
  border_size = 0,
  rounding = 0,
})
-- A Proton app's dialogs open where Wine asks, which on this layout is often off on the other
-- monitor (Battle.net's opened on workspace 5 at x=-480, dimming its own window). A floating window
-- with a tiled sibling of the same process joins that sibling's workspace, centered.
hl.on("window.open", function(w)
  if not w or not w.floating or not (w.class or ""):find("^steam_app_") then
    return
  end
  for _, o in ipairs(hl.get_windows()) do
    if o.pid == w.pid and o.address ~= w.address and not o.floating and o.workspace then
      local target = "address:" .. w.address
      hl.dispatch(hl.dsp.window.move({ workspace = tostring(o.workspace.id), window = target, follow = false }))
      hl.dispatch(hl.dsp.window.center({ window = target }))
      return
    end
  end
end)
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
-- Proton names EVERY window of a prefix `steam_app_<prefix>` (apps/umu-games.nix), so inside the
-- Battle.net prefix the game is told apart by its title.
hl.window_rule({ match = { class = "^(steam_app_battlenet)$", title = "^(Hearthstone)$" }, render_unfocused = true })
-- Any FULLSCREEN game keeps the cursor on its own monitor: plain Wine (`*.exe`), Proton
-- (`steam_app_<id>`, Steam, Hydra and umu alike) and gamescope. Windowed and the launchers stay
-- free, the LG is one flick away.
hl.window_rule({
  match = { class = "^(.*\\.exe|steam_app_.+|gamescope)$", fullscreen = true },
  confine_pointer = true,
  -- Frames go out the moment they are done instead of on the next vblank: the input lag a
  -- compositor adds, gone. It only tears with the game alone on its monitor, VRR (misc.vrr) still
  -- covers the range below 180/144 Hz. docs/notes/desktop/hypr.md
  immediate = true,
})
-- Cities: Skylines II (Hydra, prefix 949230) locks the pointer for its hold-to-orbit camera, and
-- the confinement above made that lock lose: the camera froze. docs/notes/desktop/hypr.md
hl.window_rule({ match = { class = "^(steam_app_949230)$" }, confine_pointer = false })
-- Roblox (Sober): the same immediate frames, but never confined, since its camera locks the pointer too.
hl.window_rule({ match = { class = "^(org\\.vinegarhq\\.Sober)$", fullscreen = true }, immediate = true })

-- The Gaming profile while ANY game window is open, gamemoderun or not: the same set as the rules
-- above, as a Lua test, since window queries match a class exactly. docs/notes/hardware/power.md
local function is_game(w)
  local class, title = (w.class or ""):lower(), w.title or ""
  -- The Battle.net client, its dialogs and Wine's helper windows share the game's class: a launcher
  -- left open would hold Gaming for hours, so only a titled window that is not Battle.net counts.
  if class == "steam_app_battlenet" then
    return title ~= "" and not title:find("^Battle%.net")
  end
  return class:match("%.exe$") ~= nil
    or class:match("^steam_app_.+$") ~= nil
    or class == "gamescope"
    or class == "org.vinegarhq.sober"
end
local gaming = nil -- unknown after a reload, so the first check always says it
local game_pids = nil
local function sync_game_hold()
  local pids = {}
  for _, w in ipairs(hl.get_windows()) do
    if w.mapped and is_game(w) then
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
for _, event in ipairs({ "window.open", "window.class", "window.title", "window.destroy" }) do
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
hl.layer_rule({ match = { namespace = "^vicinae-zone$" }, animation = "fade" })

-- Orca opens at login (my.autostart.orca) on workspace 2, where it is used, without taking focus,
-- so the boot still lands on 1. docs/notes/apps/orca.md
hl.window_rule({
  name = "orca-workspace",
  match = { class = "^(orca)$" },

  workspace = "2 silent",
})
