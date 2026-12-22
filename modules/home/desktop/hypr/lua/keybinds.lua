-- Keybinds (parity with the Arch/Kingston). The comments here GENERATE the SUPER+H cheatsheet.
-- The monitor pcall fallback is load-order critical; every why: docs/notes/desktop/keybinds.md
local ok_M, M = pcall(dofile, os.getenv("HOME") .. "/.config/theme/monitors.lua")
if not ok_M or type(M) ~= "table" then M = { primary = "DP-1", secondary = "DP-2" } end

local mainMod = "SUPER"

-- The tape's refit (tape.lua): the binds below that stack or unstack ask for it.
local tape = dofile(os.getenv("HOME") .. "/.config/hypr/lua/tape.lua")
-- A layout message, then the refit: stacking or unstacking changes how many columns share.
local function then_fit(msg)
  local d = hl.dsp.layout(msg)
  return function()
    hl.dispatch(d)
    tape.fit_soon()
  end
end

-- The programs the binds below call (tools adapted to NixOS).
local terminal       = "kitty"            -- SUPER+RETURN
local terminalWithAi = "kitty claude"     -- SUPER+BACKSPACE (Claude Code in the terminal)
local launcherApps   = "vicinae toggle"   -- SUPER+Q (apps, files, calculator, scripts; desktop/vicinae)
local fileManager    = "dolphin"          -- SUPER+E [it used to be thunar]
local sound          = "pavucontrol"      -- SUPER+S (the audio mixer)
local bluetooth      = "blueman-manager"  -- SUPER+B

-- The main apps and actions
hl.bind(mainMod .. " + Q",         hl.dsp.exec_cmd(launcherApps))                 -- launcher (Vicinae)
-- SUPER alone, on RELEASE and only as a click (no mouse drag in between): the Windows-key menu.
hl.bind(mainMod .. " + SUPER_L",   hl.dsp.exec_cmd("qs ipc call notif toggle"), { release = true, click = true })  -- the NixOS Center
hl.bind(mainMod .. " + X",         hl.dsp.exec_cmd("qs ipc call bar toggle center")) -- the NixOS Center, pinned (A went to the tape)
hl.bind(mainMod .. " + U",         hl.dsp.exec_cmd("qs ipc call bar toggleBand")) -- uncover: the windows take the band's share on the standing screen, or give it back
hl.bind(mainMod .. " + RETURN",    hl.dsp.exec_cmd(terminal))                     -- terminal
hl.bind(mainMod .. " + BACKSPACE", hl.dsp.exec_cmd(terminalWithAi))               -- terminal with AI (Claude Code)
hl.bind(mainMod .. " + E",         hl.dsp.exec_cmd(fileManager))                  -- files (Dolphin)
hl.bind(mainMod .. " + S",         hl.dsp.exec_cmd(sound))                        -- audio mixer
hl.bind(mainMod .. " + B",         hl.dsp.exec_cmd(bluetooth))                    -- bluetooth
hl.bind(mainMod .. " + C",         hl.dsp.window.close())                         -- close the window
hl.bind(mainMod .. " + V",         hl.dsp.window.float({ action = "toggle" }))    -- float
hl.bind(mainMod .. " + F",         hl.dsp.window.fullscreen({ mode = "fullscreen", action = "toggle" }))  -- fullscreen
hl.bind(mainMod .. " + P",         hl.dsp.window.pseudo())                        -- pseudo (a dwindle thing; a no-op on scrolling, but it answers ok and raises no toast)
hl.bind(mainMod .. " + SHIFT + M", hl.dsp.exec_cmd("hyprctl reload"))             -- reload the config
-- The cheatsheet, generated from THIS file at runtime. H and not "/" for the Moonlight reason
-- below.
hl.bind(mainMod .. " + H",         hl.dsp.exec_cmd("keybinds-cheatsheet"))        -- help: the shortcut list
-- lock: `session-lock` is the lockscreen module's; the rest is the fallback for a profile from
-- before that command existed.
hl.bind(mainMod .. " + L", hl.dsp.exec_cmd("command -v session-lock >/dev/null && exec session-lock; systemctl --user start lockscreen.service; loginctl lock-session")) -- lock the screen
-- Switch user: GDM's greeter on a new VT while this session keeps running (only the t480s has it).
hl.bind(mainMod .. " + SHIFT + L", hl.dsp.exec_cmd("command -v switch-user >/dev/null && exec switch-user")) -- switch user (the greeter)
-- The app vault (vault.lua): hide every sensitive app now, or ask the password for the hidden ones.
hl.bind(mainMod .. " + CTRL + L",  hl.dsp.exec_cmd("qs ipc call vault lock"))     -- vault: hide the sensitive apps
hl.bind(mainMod .. " + CTRL + V",  hl.dsp.exec_cmd("qs ipc call vault hidden"))   -- vault: unlock the hidden apps
-- Wallpaper, the I family it had on Arch (SUPER+I alone is the tape's consume). The gallery is
-- Skwd-wall's (the desk only); a second press closes it. docs/notes/desktop/wallpaper.md
hl.bind(mainMod .. " + SHIFT + I",  hl.dsp.exec_cmd("wallpaper-picker"))          -- gallery for the focused monitor (toggle)
hl.bind(mainMod .. " + CTRL + I",   hl.dsp.exec_cmd("wallpaper-shuffle both"))    -- new random wallpaper on both monitors

-- The "/" key over remote access: Moonlight does not send the ABNT2 "/ ?", so ScrollLock is
-- remapped. `code:97` and NOT `slash`, because of xkb modifier: docs/notes/desktop/keybinds.md
hl.bind("Scroll_Lock",         hl.dsp.send_shortcut({ mods = 0,       key = "code:97", window = "activewindow" }))  -- "/"
hl.bind("SHIFT + Scroll_Lock", hl.dsp.send_shortcut({ mods = "SHIFT", key = "code:97", window = "activewindow" }))  -- "?" (Shift+/)

-- clipboard: Vicinae's history (text, images, pins; desktop/vicinae), and clipboard-push.
hl.bind(mainMod .. " + SHIFT + V", hl.dsp.exec_cmd("vicinae vicinae://launch/clipboard/history"))  -- clipboard history
hl.bind(mainMod .. " + ALT + V",   hl.dsp.exec_cmd("clipboard-push"))  -- scp it to the workstation and copy the REMOTE path (an image for a TUI over ssh)

-- Straight into one Vicinae command; `toggle` closes it when it is already open.
hl.bind(mainMod .. " + R",         hl.dsp.exec_cmd("vicinae 'vicinae://launch/@v1cferr/repositories/repositories?toggle=true'"))  -- my repositories (GitHub + FAI GitLab)
hl.bind(mainMod .. " + K",         hl.dsp.exec_cmd("vicinae 'vicinae://launch/@pavle99/zed-recents/open-recents?toggle=true'"))  -- Zed's recent projects
hl.bind(mainMod .. " + SHIFT + E", hl.dsp.exec_cmd("vicinae 'vicinae://launch/core/search-emojis?toggle=true'"))  -- emoji picker
hl.bind(mainMod .. " + SHIFT + P", hl.dsp.exec_cmd("vicinae 'vicinae://launch/@bl4zee1g/bitwarden/browse-vault?toggle=true'"))  -- Bitwarden vault (rbw)

-- VPN: SUPER+N = UFSCar (GlobalProtect), SHIFT+N = FAI (nxBender), CTRL+N disconnects all.
-- On-demand systemd services (modules/nixos/network/vpn.nix); the `vpn` CLI needs no password (polkit).
hl.bind(mainMod .. " + N",         hl.dsp.exec_cmd("vpn connect ufscar"))
hl.bind(mainMod .. " + SHIFT + N", hl.dsp.exec_cmd("vpn connect fai"))
hl.bind(mainMod .. " + CTRL + N",  hl.dsp.exec_cmd("vpn disconnect all"))

-- Restarting Quickshell: rarely needed, since the QML hot-reloads; useful when it hangs.
hl.bind(mainMod .. " + ESCAPE",    hl.dsp.exec_cmd("qs-restart")) -- restart Quickshell (a Repeater delegate does not pick up the hot-reload)

-- Minimize: it sends the OTHER windows of the workspace to special:minimized (a toggle).
hl.bind(mainMod .. " + M",         hl.dsp.exec_cmd("minimize-others"))
hl.bind(mainMod .. " + CTRL + M",  hl.dsp.workspace.toggle_special("minimized"))  -- open/close the special

-- Focus between windows (the arrows)
hl.bind(mainMod .. " + left",  hl.dsp.focus({ direction = "left" }))
hl.bind(mainMod .. " + right", hl.dsp.focus({ direction = "right" }))
hl.bind(mainMod .. " + up",    hl.dsp.focus({ direction = "up" }))
hl.bind(mainMod .. " + down",  hl.dsp.focus({ direction = "down" }))
-- WASD on the left hand: A/D walk THIS workspace's tape and wrap at its ends (a layout message,
-- so never onto the other monitor, unlike the arrows); W climbs a stack (S stays the mixer).
hl.bind(mainMod .. " + A",     hl.dsp.layout("focus l"))               -- focus the column on the left (this workspace)
hl.bind(mainMod .. " + D",     hl.dsp.layout("focus r"))               -- focus the column on the right (this workspace)
hl.bind(mainMod .. " + W",     hl.dsp.focus({ direction = "up" }))     -- focus the window above, in a stack

-- The scrolling layout's tape (global; see appearance.lua). NO GUARD, because ALL workspaces
-- are scrolling: if any goes back to dwindle, read docs/notes/desktop/keybinds.md FIRST.
hl.bind(mainMod .. " + comma",          hl.dsp.layout("move -col"))       -- tape left, 1 column
hl.bind(mainMod .. " + period",         hl.dsp.layout("move +col"))       -- tape right, 1 column
-- The MX Master's thumbwheel = SUPER plus the horizontal wheel; logiops no longer diverts it,
-- and the 300ms scroll_event_delay stopped mattering for a COLUMN jump. See the notes.
hl.bind(mainMod .. " + CTRL + A",       hl.dsp.layout("move -col"))       -- tape left, focus unchanged
hl.bind(mainMod .. " + CTRL + D",       hl.dsp.layout("move +col"))       -- tape right, focus unchanged
hl.bind(mainMod .. " + mouse_left",     hl.dsp.layout("move -col"))       -- thumbwheel left
hl.bind(mainMod .. " + mouse_right",    hl.dsp.layout("move +col"))       -- thumbwheel right
-- The VERTICAL wheel moves along the tape too (it used to switch workspaces, never used).
-- Like reading a page: scrolling DOWN goes right, UP goes left (flipped by hand 17/10/2026).
hl.bind(mainMod .. " + mouse_down",     hl.dsp.layout("move +col"))       -- wheel down = tape right
hl.bind(mainMod .. " + mouse_up",       hl.dsp.layout("move -col"))       -- wheel up = tape left
-- Reordering and resizing columns. swapcol moves the WHOLE COLUMN and wraps; to move one
-- window out of a stack, expel (SUPER+O) first.
hl.bind(mainMod .. " + SHIFT + comma",  hl.dsp.layout("swapcol l"))       -- swap with the column on the left
hl.bind(mainMod .. " + SHIFT + period", hl.dsp.layout("swapcol r"))       -- swap with the column on the right
hl.bind(mainMod .. " + SHIFT + A",      hl.dsp.layout("swapcol l"))       -- swap with the column on the left (WASD)
hl.bind(mainMod .. " + SHIFT + D",      hl.dsp.layout("swapcol r"))       -- swap with the column on the right (WASD)
hl.bind(mainMod .. " + ALT + comma",    hl.dsp.layout("colresize -conf")) -- cycle the width down, ONLY the active column
hl.bind(mainMod .. " + ALT + period",   hl.dsp.layout("colresize +conf")) -- cycle the width up, ONLY the active column
-- View modes: they change the WHOLE tape (ALT+,/. above is only the active column).
-- `fit all` is not `colresize all N`, which does not bring the view along: the notes.
hl.bind(mainMod .. " + CTRL + G",       hl.dsp.layout("fit all"))           -- SEE EVERYTHING: it squeezes the whole tape onto the screen
hl.bind(mainMod .. " + CTRL + period",  hl.dsp.layout("colresize all 1.0")) -- FOCUS: everything at 100% (1 window per screen)
hl.bind(mainMod .. " + CTRL + comma",   hl.dsp.layout("colresize all 0.5")) -- everything at 50% (2 side by side, fixed)
-- Stacking and unstacking windows inside the column.
hl.bind(mainMod .. " + I",              then_fit("consume"))              -- pull the window into the previous column
hl.bind(mainMod .. " + O",              then_fit("expel"))                -- expel the window into a column of its own
-- The same pair on WASD: ALT+A stacks the window under the left column, ALT+D puts it back beside.
hl.bind(mainMod .. " + ALT + A",        then_fit("consume"))              -- stack into the column on the left
hl.bind(mainMod .. " + ALT + D",        then_fit("expel"))                -- unstack: side by side again
-- `fit active` and NOT `fit_into_view`: 0.55.4 answers "no such layoutmsg". Every layout
-- message requires a FOCUSED window.
hl.bind(mainMod .. " + G",              hl.dsp.layout("fit active"))      -- recenter the active column
hl.bind(mainMod .. " + SHIFT + G",      hl.dsp.layout("fit expand"))      -- expand the window into the free space

-- Focus by monitor: F1 = the main one, F2 = the secondary. The names: my.monitors.
hl.bind(mainMod .. " + F1", hl.dsp.focus({ monitor = M.primary }))
hl.bind(mainMod .. " + F2", hl.dsp.focus({ monitor = M.secondary }))

-- A window's place on screen, for a left-to-right order on the tape (`at` is {x, y} or {x = , y = }).
local function at_of(w)
  local a = type(w.at) == "table" and w.at or {}
  return a.x or a[1] or 0, a.y or a[2] or 0
end

-- Tape order: left to right, then top to bottom inside a stack.
local function by_position(a, b)
  local ax, ay = at_of(a)
  local bx, by = at_of(b)
  if ax ~= bx then return ax < bx end
  return ay < by
end

-- SUPER+N goes to workspace N; pressed again while already there, it focuses that workspace's next
-- window, left to right on the tape, wrapping.
local function workspace_or_next(i)
  return function()
    local ws = hl.get_active_workspace()
    if not (ws and ws.id == i) then
      return hl.dispatch(hl.dsp.focus({ workspace = i }))
    end
    local list = {}
    for _, w in ipairs(hl.get_windows()) do
      if w.mapped and not w.hidden and w.workspace and w.workspace.id == i then list[#list + 1] = w end
    end
    if #list < 2 then return end
    table.sort(list, by_position)
    local active = hl.get_active_window()
    local nxt = list[1]
    for k, w in ipairs(list) do
      if active and w.address == active.address then nxt = list[k % #list + 1] end
    end
    return hl.dispatch(hl.dsp.focus({ window = "address:" .. nxt.address }))
  end
end

-- Workspaces 1 to 8 (SUPER switches, then cycles its windows; SUPER+SHIFT moves the window). 1-4 primary, 5-8 secondary.
for i = 1, 8 do
  hl.bind(mainMod .. " + " .. i,         workspace_or_next(i))
  hl.bind(mainMod .. " + SHIFT + " .. i, hl.dsp.window.move({ workspace = i }))
end

-- Relative navigation (the previous/next workspace).
-- KEYBOARD ONLY: the wheel left here and went to the tape.
hl.bind(mainMod .. " + TAB",         hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + SHIFT + TAB", hl.dsp.focus({ workspace = "e-1" }))

-- Moving the active window between monitors: CTRL+left to the secondary, CTRL+right to the main one.
hl.bind(mainMod .. " + CTRL + left",  hl.dsp.window.move({ monitor = M.secondary }))
hl.bind(mainMod .. " + CTRL + right", hl.dsp.window.move({ monitor = M.primary }))

-- Mouse: move / resize the window. The RESIZE is what puts one window beside another, since
-- scrolling implements a real resize-drag; the DRAG only stacks. See the notes.
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(),   { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })

-- "Arrange side by side", in one click. On scrolling EVERY sideways move STACKS (hardcoded in
-- CScrollingAlgorithm), so this UNDOES instead: expel, then the refit splits the screen.
hl.bind(mainMod .. " + mouse:274", then_fit("expel"))                             -- middle click: unstack plus refit

-- SUPER+T: "one full height on the left, the rest stacked on the right" ([A | B/C/...]) in one
-- key. Every tiled window right of the 2nd column is consumed into it, left to right; then the
-- refit halves the screen. Columns are told apart by their x on screen.
local consumeCol = hl.dsp.layout("consume")
hl.bind(mainMod .. " + T", function()                                             -- tile: left full, right stacked
  local ws, active = hl.get_active_workspace(), hl.get_active_window()
  if not (ws and active) then return end
  local wins, seen, cols = {}, {}, {}
  for _, w in ipairs(hl.get_windows()) do
    if w.mapped and not w.hidden and not w.floating and w.workspace and w.workspace.id == ws.id then
      local x = at_of(w)
      wins[#wins + 1] = w
      if not seen[x] then seen[x] = true; cols[#cols + 1] = x end
    end
  end
  if #cols < 2 then return end
  table.sort(cols)
  table.sort(wins, by_position)
  for _, w in ipairs(wins) do
    if at_of(w) > cols[2] then
      hl.dispatch(hl.dsp.focus({ window = "address:" .. w.address }))
      hl.dispatch(consumeCol)
    end
  end
  hl.dispatch(hl.dsp.focus({ window = "address:" .. active.address }))
  tape.fit_soon()
end)

-- Media / volume / brightness keys.
-- locked = it works with the screen locked; repeating = it repeats while held.
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume -l 1 @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })  -- volume up (capped at 100%)
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"),      { locked = true, repeating = true })  -- volume down
hl.bind("XF86AudioMute",        hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"),     { locked = true, repeating = true })  -- mute the output
hl.bind("XF86AudioMicMute",     hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),   { locked = true, repeating = true })  -- mute the microphone
-- play/pause/next/prev on the player the shell shows (Media.qml), not playerctl's own pick.
hl.bind("XF86AudioNext",  hl.dsp.exec_cmd("qs ipc call mpris next"),      { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("qs ipc call mpris playPause"), { locked = true })
hl.bind("XF86AudioPlay",  hl.dsp.exec_cmd("qs ipc call mpris playPause"), { locked = true })
hl.bind("XF86AudioPrev",  hl.dsp.exec_cmd("qs ipc call mpris previous"),  { locked = true })
-- brightness = the panel's backlight, or hyprsunset's gamma where there is none; the OSD is Quickshell's.
hl.bind("XF86MonBrightnessUp",   hl.dsp.exec_cmd("brightness-osd up"),   { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("brightness-osd down"), { locked = true, repeating = true })
-- Brightness (gamma): SUPER+Vol up = brighter, SUPER+Vol down = darker, SUPER+SHIFT+B resets.
-- NOT SHIFT+0, which consumed the keystroke and made ")" untypable on ABNT2.
hl.bind(mainMod .. " + XF86AudioRaiseVolume", hl.dsp.exec_cmd("brightness-osd up"),   { locked = true, repeating = true })
hl.bind(mainMod .. " + XF86AudioLowerVolume", hl.dsp.exec_cmd("brightness-osd down"), { locked = true, repeating = true })
hl.bind(mainMod .. " + SHIFT + B",      hl.dsp.exec_cmd("brightness-osd reset"), { locked = true })

-- Screenshot (Flameshot v15, copied as ONE png by flameshot-copy). Print = the native flow;
-- SUPER+SHIFT+S = the KEYBOARD flow, a submap where 1/2 pick the monitor and Esc cancels.
-- See docs/notes/apps/flameshot.md
hl.bind("Print",                   hl.dsp.exec_cmd("flameshot-copy gui"))
hl.bind(mainMod .. " + SHIFT + S", hl.dsp.exec_cmd("flameshot-screenshot"))

hl.define_submap("screenshot", function()
  -- By ROLE and never by position: 1 is the MAIN panel here, in sc1 and in wp1. The pick script
  -- still resolves the preview's slice from the physical order, so a swap changes nothing.
  hl.bind("1",      hl.dsp.exec_cmd("flameshot-pick " .. M.primary))   -- the main one
  hl.bind("2",      hl.dsp.exec_cmd("flameshot-pick " .. M.secondary)) -- the secondary
  hl.bind("escape", hl.dsp.exec_cmd("flameshot-cancel"))        -- cancel plus leave the submap
end)

-- Live Captions (apps/livecaptions.nix): opens the caption strip, or closes it when it is up.
hl.bind(mainMod .. " + SHIFT + C", function()                                    -- live captions (English) on/off
  for _, w in ipairs(hl.get_windows()) do
    if w.class == "net.sapples.LiveCaptions" then
      return hl.dispatch(hl.dsp.window.close({ window = "address:" .. w.address }))
    end
  end
  return hl.dispatch(hl.dsp.exec_cmd("livecaptions"))
end)

-- Screen recording (wl-screenrec). SUPER+SHIFT+R starts AND stops: idle, it enters a submap where
-- 1/2 pick the monitor and R a region; recording, it stops and offers the GIF. docs/notes/apps/screenrec.md
hl.bind(mainMod .. " + SHIFT + R", hl.dsp.exec_cmd("screenrec-toggle"))

hl.define_submap("screenrec", function()
  local leave = hl.dsp.exec_cmd("hyprctl dispatch 'hl.dsp.submap(\"reset\")'")
  hl.bind("1",      hl.dsp.exec_cmd("screenrec-start primary"))   -- record the main one
  hl.bind("2",      hl.dsp.exec_cmd("screenrec-start secondary")) -- record the secondary
  hl.bind("R",      hl.dsp.exec_cmd("screenrec-start region"))    -- record a region (slurp)
  hl.bind("escape", leave)                                        -- cancel
end)

-- The blue light filter. The service already changes temperature by time of day; these are
-- one-off MANUAL overrides, held until the schedule's next profile takes over.
hl.bind(mainMod .. " + F9",         hl.dsp.exec_cmd("systemctl --user is-active --quiet hyprsunset && systemctl --user stop hyprsunset || systemctl --user start hyprsunset")) -- toggle the service
hl.bind(mainMod .. " + SHIFT + F9", hl.dsp.exec_cmd("hyprctl hyprsunset identity"))         -- filter OFF (natural colors)
hl.bind(mainMod .. " + CTRL + F9",  hl.dsp.exec_cmd("hyprctl hyprsunset temperature 3000")) -- night (warm)
hl.bind(mainMod .. " + ALT + F9",   hl.dsp.exec_cmd("hyprctl hyprsunset temperature 2000")) -- the small hours (very warm)

-- The laptop touchpad by hand, over touchpad-auto (absent on the desk, so the bind is a no-op).
hl.bind(mainMod .. " + CTRL + T", hl.dsp.exec_cmd("command -v touchpad-auto >/dev/null && touchpad-auto toggle")) -- touchpad on/off
