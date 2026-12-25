# Hyprland: the Lua config and its session services

`modules/home/desktop/hypr.nix`. The compositor and the session come from `modules/nixos/`
(`programs.hyprland.enable`); here it is ONLY the config file plus the helper services, following
the folder rule (`modules/home/` configures, it does not install).

Docs: <https://wiki.hypr.land>

## The Lua format, and hot-reload

The Lua format (Hyprland 0.55+) replaces the old `hyprland.conf` (hyprlang), which is deprecated.
`hl` is a global object injected by Hyprland, and if `hyprland.lua` exists it is loaded instead of
the `.conf`.

`hyprland.lua` does NOT live in the store: it comes through `mkOutOfStoreSymlink` from the real
files in the repo. The entrypoint only does a `dofile` of the modules in `~/.config/hypr/lua/*.lua`,
one subject per file: monitors, glass, appearance, input, keybinds, rules, autostart, environment.

Editing any `.lua` plus `hyprctl reload` applies immediately, with NO rebuild. Same scheme as
quickshell. The scripts the binds call (`minimize-others`, `brightness-osd`) go
to the PATH through `home.packages`, so the modules invoke them by NAME, which is what lets the
`.lua` files stay static.

The keybinds and window rules are at PARITY with the Arch/Kingston setup (the Arch tree, tag `archive/arch-final`), with
the tools adapted to the NixOS stack (Vicinae, dolphin, quickshell).

Idleness and the lock screen live in [`lockscreen.md`](lockscreen.md).

## The user systemd session

greetd launches Hyprland "raw", with no systemd integration, so `graphical-session.target`, which
the desktop's `--user` services use as `WantedBy`, was never activated and none of them came up at
login.

`hyprland-session.target` activates it through `BindsTo` (`graphical-session.target` refuses a
manual start, only a dependency works), and autostart starts it. It mirrors what the
`wayland.windowManager.hyprland` module would do, since here the config is raw.

## The remote access safety net

`autostart.lua` brings the target up through `exec-once`. That has a hole that cost dearly on
29/07: if the Lua config BLOWS UP, the following modules do not run, and "autostart" comes after
"monitors", so the target never comes up and the machine is left WITHOUT Sunshine and WITHOUT
Quickshell. Remotely that is unrecoverable: Hyprland is alive, but nothing that depends on
`graphical-session.target` is.

`hypr-session-ensure` takes remote access out of the config's hands. It checks the compositor's
SOCKET, which exists even with a broken config, and brings the target up on its own. Redundant with
the `exec-once` on purpose, since `systemctl start` on an already active target is a no-op.

It has to DERIVE the environment from the socket, not read it from the config, because it runs
outside the compositor: `HYPRLAND_INSTANCE_SIGNATURE` is the directory name in
`$XDG_RUNTIME_DIR/hypr/` (take the newest mtime, since the dir survives a crash) and
`WAYLAND_DISPLAY` is the first `wayland-N` socket, ignoring the `.lock` ones. Without those two in
the `systemd --user` environment, the session's services come up unable to talk to the compositor.

`DISPLAY` is derived too, from the first `X<N>` socket in `/tmp/.X11-unix` (Xwayland's). Missing it
was measured on 06/11/2026: a nested Hyprland wiped the manager's environment, this path brought the
target back with only the Wayland pair, and Dropbox (an X11 tray client) restarted with no
`DISPLAY` and drew no icon for two days. The `exec-once` imports `DISPLAY` for the same reason.

**A TIMER, not a path unit.** With `PathExistsGlob` systemd re-triggers while the condition stays
true, so the oneshot exits, the socket is still there, it triggers again, and it loops until
`unit-start-limit-hit`. Tested; it failed exactly like that. A path unit only works when the
service CONSUMES the path. A timer is idempotent by construction and costs nothing.

**The journal discipline**: it runs every 30 s, so `LogLevelMax = "warning"` is required. Without
it SYSTEMD logs "Starting…/Finished…" on its own and drowns the journal (measured: 1708 lines in
one day). Making the script exit silently is NOT enough, since those lines are systemd's, not the
script's. `warning` cuts the info out and lets through what the script emits with the `<4>` prefix,
which is precisely the time it acted.

## The three helper scripts

### `minimize-others` (SUPER+M)

Sends the OTHER windows of the current workspace to `special:minimized`; pressing again brings them
back. Rewritten for the 0.55 Lua dispatch, since the old `hyprctl dispatch movetoworkspacesilent`
broke; now it is `hl.dsp.window.move` with `follow=false` (silent).

It keeps a state file per workspace so the toggle knows what to restore, and has a fallback: if the
state was lost but there ARE windows in `special:minimized`, restore everything.

### `brightness-osd` (SUPER+Vol)

"Brightness" through hyprsunset's gamma, because this desktop has no real backlight (brightnessctl
and ddcutil are absent). It shows Quickshell's NATIVE OSD, a bottom-center bar, through IPC, and it
is not a toast. It only has an effect with hyprsunset running.

It reads the current gamma, computes the new one and CLAMPS it to `[20, 150]` by setting an
ABSOLUTE value, because hyprsunset only clamps the CEILING (`max-gamma`); below that it went to 0
or negative and glitched the screen.

One trap: the gamma comes back as a FLOAT (for instance `90.000015`), so take only the integer part
by cutting at the dot. Otherwise `tr -dc '0-9'` would join the digits into `90000015` and the value
would explode.

### `hypr-monitor-watch`

Listens to Hyprland's events (socket2) and runs `hyprctl reload` when a monitor CONNECTS or
DISCONNECTS, which recalculates the layout and kills the ghost monitor.

**What the reload does NOT do is move the workspaces**, and this note claimed it did until
30/08/2026. MEASURED with the service STOPPED, using a headless output as a stand-in for the
secondary, which the `hl.monitor` rule then places exactly like the real one: on disconnect
Hyprland gathers ws 5 to 8 onto the primary, and on reconnect it puts them BACK, windows included,
with NO reload in between. 0.55.4 re-homes by RULE on both edges, so the reload is a belt and
braces step and not what does the moving.

What was genuinely broken on a disconnect was the BAR, which had no button for the orphans:
[`bar.md`](bar.md).

It is a `systemd --user` service and NOT an `exec-once` in the Lua, so it does not duplicate on
reload. The `sleep 0.4` lets Hyprland settle the hotplug before the reload.

## What is in `home.packages` here

The Hyprland SESSION tools the Lua invokes, with app and config in home (rule 4): the three scripts
above, plus `wl-clipboard` and `wl-clip-persist` as the clipboard's base (the history is Vicinae's,
[vicinae.md](vicinae.md)), `playerctl` to inspect and drive MPRIS players by hand, and
`pavucontrol` as the mixer on SUPER+S. The media keys do NOT use `playerctl`: they call
`qs ipc call mpris playPause|next|previous`, so they drive the player the shell shows
([quickshell.md](quickshell.md#audio-and-media)), at the cost of doing nothing while the shell is
down. The launcher is Vicinae too, in `desktop/vicinae/`.

`pamixer` left this list on 25/12/2026: no bind, script or widget calls it, so it is a module of its
own ([`pamixer.nix`](../../../modules/home/desktop/pamixer.nix)) that only the desk imports.

## The Lua modules

`hyprland.lua` only loads the modules, in order, from `~/.config/hypr/lua/`. `hl` is global and
stays visible inside every module loaded through `dofile`. The order is load-bearing: `autostart`
comes late, so anything that aborts an earlier module leaves the session with no services.

| Module        | Subject                                                                                 |
| ------------- | --------------------------------------------------------------------------------------- |
| `environment` | `hl.env`: the cursor, the Qt theme, the Wayland platform                                |
| `monitors`    | `hl.monitor` plus `hl.workspace_rule`                                                   |
| `glass`       | HyprGlass, only when `my.hypr.hyprglass.enable` names it ([hyprglass.md](hyprglass.md)) |
| `appearance`  | general, decoration, animations                                                         |
| `effects`     | blur and shadow, run by `appearance` ([theme.md](theme.md#no-blur-on-battery))          |
| `input`       | the ABNT2 keyboard plus the mouse                                                       |
| `autostart`   | `hl.on("hyprland.start")`                                                               |
| `rules`       | `hl.window_rule`                                                                        |
| `keybinds`    | every `hl.bind`, see [`keybinds.md`](keybinds.md)                                       |

### The `pcall` fallback, repeated in four modules

Four modules read a Nix-generated data file, and each wraps the `dofile` in a `pcall` with a
literal fallback. That repetition is deliberate: if the file is missing (the first boot before a
rebuild, or new data not generated yet) a bare `dofile` BLOWS UP and aborts the config, and since
"autostart" comes later in the load order, the session comes up with NO services.

Do NOT factor it into a global helper: Hyprland does not share globals between `dofile` calls.

### Appearance

Ported from the Arch `look-and-feel.conf` (Tokyo Night), adapted to the Lua 0.55 API. The palette
comes from Nix as hexes WITHOUT `#`, and the borders and shadow assemble `rgba(<hex><alpha>)`.

In the Lua API a gradient border is the table `{ colors = {...}, angle = N }`; the hyprlang string
does not stick.

`layout = "scrolling"` is global, on ALL the workspaces, native in 0.55. `column_width = 1.0` is
the ONLY value away from the default (0.5); the other six `scrolling` settings already are what we
want, so they are not written. The `dwindle` block left along with the layout.

Three `misc` settings worth keeping:

- **`vrr = 1`** (VRR always on, both panels), since 17/10/2026: games in a window or borderless get
  it too, not only fullscreen ones. Always-on was vetoed back on Arch for the lockscreen freeze
  NVIDIA gave, which does NOT reproduce on the Arc (`xe`). If a panel flickers on the desktop, the
  fallback is `vrr = 2` (fullscreen only), which works since 0.56.2. The history of 2:
  **2 never fired on 0.55.4** (measured 17/10/2026 with vkcube, XWayland and native alike): the
  scrolling layout answered a fullscreen request with `FULLSCREEN_REQUEST_HANDLED_BY_LAYOUT`, which
  cleared the workspace's fullscreen flag that `ensureVRR` checks. Fixed in 0.56.2 (#15660), which
  is why Hyprland now comes from unstable. Verified on 0.56.2 on BOTH panels: off on the desktop,
  on with a fullscreen window, off again when it closes (`VRR_ENABLED` in `drm_info`).
  Gotcha when testing: `hyprctl reload` keeps a monitor's ACTIVE rule (its `vrr` included) unless
  the mode, position or scale changes, so a removed per-monitor `vrr` lingers until a mode change or
  a new session. And on 0.56 `hyprctl monitors` reports the output's pending `adaptiveSync`.
- **`allow_session_lock_restore = true`**, a safety net against a lockout: if the lock client dies,
  a new one REATTACHES to the locked session instead of refusing, which avoids a `sudo reboot` to
  escape an orphaned lock screen. The launcher relies on it (a QML lock that dies locked is replaced
  by hyprlock), and so does the TTY rescue, whose hand-started hyprlock the unit's `ExecCondition`
  covers.
- **`render_unfocused_fps = 30`**, the GLOBAL ceiling for the windows that carry the
  `render_unfocused` rule (a game on a workspace that is off screen). It is 30 and not the default
  15 because 15 measured JITTERY; the table is in "Window rules" below.

**Tearing for fullscreen games**, since 06/12/2026: `general.allow_tearing = true` only lets a
window ask for it, and the one rule that asks is the fullscreen-game rule in `rules.lua`
(`immediate`, the same `.exe`/`steam_app_N`/gamescope set as `confine_pointer`). A frame then goes
out when it is done instead of on the next vblank, which removes the compositor's added input lag.
It only tears with the game fullscreen and alone on its monitor; below the panel's refresh VRR
already presents without tearing, so it shows only past 180/144 fps. Upstream calls it
experimental and driver-dependent: if a game flickers or stutters on the `xe`, revert per game by
matching its class with `immediate = false`, or globally by setting `allow_tearing` back to
`false`. The `content = "game"` tag from upstream's examples stays out: on Hyprland it
oversaturates HDR games.

**A game that locks the pointer opts out of `confine_pointer`.** Cities: Skylines II (Hydra,
`steam_app_949230`) orbits its camera while a mouse button is held, by hiding the cursor and locking
the pointer through Wine and XWayland. Fullscreen and alone on the monitor the camera did not move;
with the Quickshell bar revealed on top, it did (16/12/2026). Tearing was not it: `allow_tearing =
false` live changed nothing. A rule with `confine_pointer = false` for the class, added live through
`hyprctl eval`, fixed it at once. The likely mechanism: a surface holds one pointer constraint at a
time, so the compositor's confinement made the game's lock lose, and a pass over the bar released it
long enough for the lock to win. Another game whose mouse-look freezes fullscreen gets the same line
with its class. Roblox ([Sober](../apps/sober.md), `org.vinegarhq.Sober`) never enters the confine
rule: its camera is the same hold-to-turn kind, so it gets `immediate` alone (reasoned on
22/12/2026, not measured).

The animations (two beziers and one spring through `hl.curve`, the tree of `hl.animation` leaves,
and the `my.theme.motion` switch that turns them off) have their own note,
[motion.md](motion.md), shared with Quickshell's half of the same motion language.

### Monitors

The connector names were confirmed through `hyprctl monitors`. The primary is the ASUS XG27ACS
(QHD 180Hz) at the origin `0x0`; the secondary is the LG ULTRAGEAR standing on its own pivot, on
the LEFT at a negative x, at its NATIVE scale. Rotated it is 1080x1920 LOGICAL, so `x = -1080`
sets it beside the primary and `y = -240` lines the two middles up.

**Why not 0.75, which was tried.** Both are 27", but the ASUS is 109 PPI and the LG 82, so at
scale 1 a widget takes about a third more desk on the LG. `82 / 109 = 0.75` divides both axes
cleanly (1440x2560 logical) and makes a logical pixel the same physical size on both panels, so it
ran from 04/10 to 11/10. It was REVERTED: below 1 the compositor renders the larger grid and
downsamples it onto the 1920x1080 panel, and on 82 PPI that left thin text too soft to read
comfortably. Any scale under 1 is the same downsampling at another ratio, so 0.8 is not a fix; the
panel's own 2560x1440 mode is the same thing done worse by the monitor's scaler, at 75 Hz. Native
pixels 1:1 win, and a size mismatch is cheaper than unreadable text. If an app that lives on the LG
feels too big, its own zoom is the tool, since Wayland has no per-monitor font size.

Quickshell does not re-read a screen's geometry on a live scale change; a reload of the shell (or a
session start) is what resizes the band.

Keeping the
main one at `0x0` is what makes a disconnected secondary clean: the primary stands alone with no
ghost offset and workspaces 5 to 8 fall back onto it automatically.

Four workspaces per monitor. `default = true` marks the workspace that opens on each monitor when
the session boots. There is no `layout` per workspace, since scrolling is global ever since the
trial on ws 2 and 6 was approved in use. If a dwindle workspace ever comes back, the tape's binds
need their guard back, or dwindle spits an error toast PER EVENT; see [`keybinds.md`](keybinds.md).

### Environment

`XCURSOR_*` covers XWayland and legacy apps plus Hyprland's fallback; `HYPRCURSOR_*` is the native
format, which falls back to XCursor when the theme has no hyprcursor variant. GTK apps pick the
cursor up from gsettings, not from here. `hl.env` reaches only what Hyprland itself starts, so the
autostart also imports the four into `systemd --user`: an app the launcher starts is a scope there,
and without them Orca (Electron) drew its own default cursor (08/12/2026).

The Qt vars are set here even though the qt module already sets them as session vars, because on
Wayland the session does not always load them. Their VALUES come from `hypr-colors.lua`, generated
from `qt.*` in `theme.nix`, so the two can never disagree again (they did until 13/10/2026: the Lua
pinned `gtk3`, see [theme](theme.md)). `QT_QPA_PLATFORM = "wayland;xcb"` makes Qt run natively with an xcb fallback:
flameshot needs it to position the overlay and picker correctly.

### Autostart

`hyprland.start` fires ONCE when the session boots, not on a reload. hypridle does NOT go here; it
is a `systemd --user` service.

It does four things:

1. Imports the Wayland env and starts `hyprland-session.target`. Without this the `--user` services
   do NOT come up at login, since greetd launches a bare Hyprland with no systemd integration.
2. **Locks at boot**, through the UNIT and not a loose lock. The machine logs itself in so
   Sunshine can come up, but the session is born LOCKED, so Moonlight lands straight on the lock.
   Going through `lockscreen.service` keeps ONE owner: a loose process would break systemd's
   idempotence, the idle lock would raise a SECOND session-lock surface on top, and two of them
   break the keyboard grab so the password field stops typing. The old `pidof ||` became the unit's
   `ExecCondition`.
3. Starts Quickshell.
4. Starts `wl-clip-persist`, which keeps a copy alive after the source app closes. On Wayland the
   clipboard's owner is the app, so without it a Flameshot image disappears when flameshot exits
   and Ctrl+V pastes nothing. The HISTORY is Vicinae's, a `--user` service not launched here
   ([vicinae.md](vicinae.md)).

### Window rules

Ported from the Arch `window-rules.conf`. A subtle global transparency (0.98 active / 0.96
inactive; none under the `liquid` glass profile, where each app paints its own translucent background
since 18/12/2026, [theme.md](theme.md)), maximize requests suppressed since that behaves better under tiling, and an XWayland
drag fix for classless floating windows that steal focus. Picture-in-Picture stays fully opaque.

**Hearthstone and the workspace that is off screen.** Leaving the game's workspace made its render
AND its audio fall behind, and both only caught up on coming back. It is not a Hyprland bug and
there is no switch that turns it off: a Wayland surface that is not on screen receives no
`wl_surface.frame` callback, so the client's next buffer swap BLOCKS and the whole game loop stops
with it, audio included. XWayland surfaces, which is what Wine and Bottles produce, are hit the
same way.

Measured with `glxgears` parked on a workspace that was off screen (0.55.4, Arc B580):

| State                                                        | FPS                      |
| ------------------------------------------------------------ | ------------------------ |
| Visible                                                      | 141.78 (vsync at 144 Hz) |
| Off screen, no rule                                          | 1.000                    |
| Off screen, `render_unfocused` + `render_unfocused_fps = 15` | 8 to 18, jittery         |
| Off screen, `render_unfocused` + `render_unfocused_fps = 30` | 30.28, steady            |

`render_unfocused = true` per class is the intended fix; the wiki's own example is Dark Souls, which
disconnects when the fps flutters. The ceiling is not per rule, it is the global
`misc.render_unfocused_fps` in appearance.lua.

The class to match is the LOWERCASED file name of the .exe, which is what Wine puts on the XWayland
window: `Hearthstone.exe` becomes `hearthstone.exe`. Another game that crawls is one more line with its
class, and only one that crawls: a D3D9 game through wined3d keeps its loop running off screen
(measured on the Ascension client, 56% of a core), so the rule would pay 30 fps of GPU for nothing.

Overwatch (DX11 through DXVK) was the second class, from 17/10/2026 until the game was uninstalled
on 04/12/2026, together with `fullscreen`: it opened TILED at 2550x1396 while rendering 2560x1440,
on a workspace that was off screen during its first load, and the game reported a lost connection
to the server. A competitive game that comes back starts from that pair.

An upstream hole worth knowing (hyprwm/Hyprland#12463): a window rendering unfocused still leans on
its MONITOR having a reason to draw, so on a completely static screen it can fall under the ceiling.
There is nothing to configure, and it did not show up in the measurement above.

Two knobs that would be relevant do NOT exist in 0.55.4: `misc:vfr` was removed in 0.55, and
`render:not_shown_fifo_lock`, which controls exactly this locking for invisible surfaces, is only on
main. Worth a look on the next bump.

**The Flameshot rule is the subtle one.** The `-1920/3840` stretch of the OLD flow (v13 with grim)
BREAKS v14, since v14 opens a monitor PICKER (a normal window) and then a fullscreen overlay on the
chosen monitor, and forcing a giant move/size scrambles the picker.

So the rule only leaves it floating and centered, with no animation. `opacity`/`no_blur`/`no_shadow`
because the overlay is a FROZEN FRAME and must not inherit the global transparency and blur.

**`suppress_event = "fullscreen"` WAS the single-monitor bug**, removed on 30/08/2026. The overlay
ASKS the compositor for fullscreen; suppressing the request left it a plain floating window, and
Hyprland centers a floating window INSIDE the reserved area. With the bar reserving 34 px at the
top, a 1080-tall overlay on a 1080-tall monitor came out at `0,17`: the frozen frame sat 17 px low,
everything under the cursor was off by that much and the bottom strip fell outside the screen. With
two monitors the FIRST window is the 900x349 PICKER, which centering places correctly, which is why
the bug only ever showed up with the TV disconnected. Measured the same day, with the line gone:
the overlay is `at 0,0 size 1920x1080 fullscreen=2` and the picker is untouched at `510,383`. The
suppression came from the Arch port and not from a v14 finding, and the wallpaper flash on close it
claimed to prevent belongs to the v13 flow: a flash is cosmetic, the 17 px were not.

It matches by TITLE, because on this box the flameshot window (both the picker and the overlay) has
an EMPTY class and the title `flameshot`. With no `float` it falls into dwindle's tiling, born
squeezed into half a screen, which is where the "bug" came from.

## Balanced geometry

Since 17/10/2026 windows get `gaps_in` 8, `gaps_out` 12 and `rounding` 12 (`appearance.lua`), so
they breathe and the wallpaper reads between them, and their corner is the shell's 12 px. The values
are `my.theme.gaps.inner`, `my.theme.gaps.outer` and `my.theme.rounding` (`palette.nix`), generated
into `hypr-colors.lua` and, for the outer gap, into Quickshell's JSON: the band's cards, the toasts
and the panels stop short of the screen's edge by the same 12 px, so they line up with the windows
(rule 11). The Lua falls back to the same numbers until a rebuild.

Measured on the live layout that day: the main monitor's windows' content at x 13, y 53 (12 of gap
plus the 1 px border, under the 40 px bar); on the standing LG the first window of a column at local
y 685 (672 + 12 + 1), two stacked windows 18 px apart (2 x 8 + 2 borders), and 13 px at every outer
edge. The scrolling layout is untouched.

## The plugin slot

`glass.lua` loads before `appearance.lua` and only does anything when `my.hypr.hyprglass.enable`
names the HyprGlass plugin; otherwise it returns at once. The whole story, versions and rollback:
[hyprglass.md](hyprglass.md).
