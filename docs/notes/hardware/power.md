# Power profiles: Balanced, Gaming, Eco

`modules/nixos/hardware/power.nix` (the daemon, the GPU half, the automatic holds),
`modules/nixos/gaming/steam.nix` (GameMode's hold), `modules/home/services/power-profile.nix`
(the user-side effects), `modules/home/desktop/hypr/lua/rules.lua` (the game-window trigger). Three operating profiles
with ONE owner of the state: power-profiles-daemon (ppd). Everything else FOLLOWS it.

| Profile                | ppd profile   | CPU (intel_pstate EPP)                    | GPU (xe, both GTs)                     | SignalSift                        | llama-swap                                                                         |
| ---------------------- | ------------- | ----------------------------------------- | -------------------------------------- | --------------------------------- | ---------------------------------------------------------------------------------- |
| Balanced (the default) | `balanced`    | `balance_performance`, the kernel default | `base`, the driver's floor             | `balanced`                        | its own 2 min `ttl`                                                                |
| Gaming                 | `performance` | `performance`                             | `base`, the driver's floor             | `gaming`                          | loaded models unloaded once                                                        |
| Eco                    | `power-saver` | `power`                                   | `power_saving`, floor at RPn (400 MHz) | `eco` (`balanced` when automatic) | loaded models unloaded once (manual Eco; the automatic one leaves its 2 min `ttl`) |

**Automatic by default** (19/10/2026). I never pick a profile: Balanced is the base (on the t480s
[plugged in as well](#on-ac-balanced-idle-or-not)), and two HOLDS move it, both released by ppd when their unit stops, when it crashes, or when I pick a
profile by hand (a manual pick always wins).

- **Away → Eco.** hypridle's 5 min listener starts the user unit `power-idle-eco`
  (`powerprofilesctl launch --profile power-saver --reason Idle --appid idle`), and coming back
  stops it. It is `PartOf=hypridle.service`, so the Sunshine guard, which stops hypridle while
  streaming, ends it too. SignalSift stays on `balanced` under THIS Eco: the free PC is when its
  heavy jobs should run. A manual Eco still pauses it. On the t480s this hold exists on battery only,
  and hypridle starts it through `power-idle` ([below](#on-battery-balanced-in-use-eco-when-idle-or-low)).
- **A game → Gaming**, by two independent triggers: GameMode (`gamemoderun`, which Hydra
  and umu-games put in front of every game) starts `gamemode-performance`; and Hyprland itself starts
  `game-performance` while any game WINDOW is mapped (`rules.lua`: `*.exe`, `steam_app_N`,
  `gamescope`, the confine rule's set, plus Sober (Roblox) and minus `battle.net.exe`, a launcher left open for hours). So a Steam game without the launch option still gets Gaming.
- **Never Eco over a game.** ppd lets a power-saver hold win over a performance one, so both
  game units stop `power-idle-eco` before holding, and `power-idle-eco` has an `ExecCondition`
  that skips it while any performance hold exists (a controller game with no keyboard input
  goes idle in hypridle's eyes).

TESTED live 19/10/2026 by starting the units by hand: `power-idle-eco` gave `power-saver`, both
GTs `power_saving` at 400 MHz and SignalSift still `balanced`; `game-performance` on top stopped
it, raised `performance`, put the GPU back on `base` at 1200 MHz and SignalSift on `gaming`; a
second `power-idle-eco` under the game was skipped by its `ExecCondition`; stopping the game hold
returned to `balanced` with no hold left. The real triggers (5 min away, a game window) are the
same units started by hypridle and Hyprland.

The GPU half runs as root (`power-profile-gpu`, the same `gdbus monitor` pattern as the user
sync): `/sys/class/drm/card0/device/tile0/gt{0,1}/freq0/power_profile` and `min_freq`. MEASURED
18/10/2026, both GTs ship `power_profile` `base` with a floor of 1200 MHz while RPn is 400; the
driver's floor is recorded once in `/var/lib/power-profile-gpu/` and restored outside Eco. The
board's `power1_cap` (210 W) is not touched: a cap only bites under load, and Eco is for light
use. The monitors are not touched either (see the LG experiment below).

The watcher is NOT ordered after ppd. ppd's upstream unit carries `After=multi-user.target`, so
`after = power-profiles-daemon.service` on a unit wanted by `multi-user.target` closes a cycle,
and systemd broke it by deleting this job: the GPU half silently never ran at boot (seen 25/10/2026).
`gdbus monitor` already reacts to ppd taking its bus name, so the ordering bought nothing.

Kept in EVERY profile: the network, the tunnel, Caddy and every published service, Syncthing,
Dropbox, the backups and their timers, Sunshine, audio. No profile suspends the machine, stops a
service, or touches the monitors' power state.

## What the CPU offers (MEASURED 18/10/2026)

The i5-11400 runs `intel_pstate` in `active` mode with HWP: governors `performance` and
`powersave`, governor `powersave`, EPP `balance_performance`, the five EPP values available
(`default performance balance_performance balance_power power`), turbo on, `cpuidle` on
`intel_idle` with C1/C2/C3 (ACPI). No `/sys/firmware/acpi/platform_profile`, so ppd drives
`intel_pstate` only. ASPM is at the kernel's `default` policy and stays there (see below).

With HWP the governor is not the lever: `powersave` already lets the hardware boost to the top,
and EPP is the hint that decides how eagerly it does. That is exactly what ppd writes.

## Why power-profiles-daemon

- It is the upstream, maintained owner of this exact knob, with a D-Bus API and polkit rules that
  let the ACTIVE session switch profiles without root (`switch-profile` and `hold-profile` are
  `allow_active yes` in 0.30), so neither Quickshell nor a script needs privileges.
- **Holds**: a client can hold a profile while it runs. ppd drops the hold when the holder exits,
  when it crashes, or when the user switches profile by hand, and then returns to the profile the
  user had picked. That is the whole "leave the game and go back to Eco, not to Balanced" rule,
  without a state file of our own.
- Quickshell 0.3.2 binds it natively (`Quickshell.Services.UPower`, `PowerProfiles`).
- The NixOS module asserts against TLP and auto-cpufreq; neither is on, and no other module here
  touches EPP or the governor (`powerManagement.cpuFreqGovernor` is null).

The profile survives reboots: ppd keeps it in `/var/lib/power-profiles-daemon/state.ini`.

## GameMode: a hold, not the governor

MEASURED 18/10/2026: GameMode had never boosted anything. Every game start logged `Requesting
update of governor policy to performance`, then `pkexec ... cpugovctl set performance: Not
authorized` and `ERROR: Failed to update cpu governor policy`, and the split-lock helper failed
the same way. The gamemode polkit rule only authorizes members of the `gamemode` group, and the
user was not in it.

The fix is two parts:

1. **The user joins `gamemode`**, which is what the NixOS module creates the group for. The
   helpers stop failing; split-lock mitigation goes off during a game, GameMode's default.
2. **The governor stays `powersave`** (`general.desiredgov`). The `performance` governor would pin
   HWP and make EPP unwritable, a second owner fighting ppd. Instead GameMode's `custom.start`
   starts the user unit `gamemode-performance`, which runs `powerprofilesctl launch --profile
   performance` around a `sleep infinity`, and `custom.end` stops it.

Why this shape: GameMode runs `start` once for the first game and `end` once after the last, so
concurrent games share one hold. The unit `BindsTo=gamemoded.service`, so a crashed GameMode
ends the hold instead of leaving the CPU on `performance`. A manual pick during a game wins:
ppd releases every hold when the user switches.

## The game fence: the rest gets only what the game leaves free

A `rebuild` during a game lagged it, although the nix-daemon already runs `SCHED_IDLE` with idle
I/O (`modules/nixos/core/core.nix`). Idle priority only decides who gets CPU TIME, and it sets no
ceiling: an idle task still fills every cycle the game leaves free. With `max-jobs 3 x cores 4`
the builds fill all 12 threads and share with the game what the scheduler cannot split:

- **SMT siblings.** A compiler on cpu8 shares physical core 2 with the game's thread on cpu2.
- **Shared L3, memory bandwidth and the package power budget.** Every core busy means a lower
  turbo for the game's cores too.

MEASURED 22/11/2026 with WoW open and a nix-daemon-only fence already up: the CPU still sat at
100%, now from Playwright tests (headless Chrome plus node) another Claude session ran inside the
VS Code scope. So the fence covers everything that is not the game, and it is ADAPTIVE (asked
for: the cores the game does not use stay available):

- **App scopes** (`app.slice`/`background.slice` `*.scope`: VS Code and what its terminals run,
  browsers, Discord, terminals) get `CPUWeight=idle` plus a `CPUQuota` recomputed every 2 s:
  `threads - ceil(game's usage) - 2 headroom`, never under 2 CPUs. With WoW on ~2 cores the rest
  can still use ~8 of the 12 threads; a game that grows shrinks them. User DAEMONS stay out on
  purpose: Sunshine, the portals and audio must not starve under a game.
- **`system.slice`** gets `CPUWeight=idle` (only what the game leaves), and the nix-daemon also
  `AllowedCPUs=my.gaming.buildCpus` (here cores 4 and 5 with their siblings, `4,5,10,11`), off
  the game's cores.
- **The game's scope is spared and measured.** Its PIDs come from GameMode (`ListGames` on
  D-Bus) and from the game windows Hyprland records in `$XDG_RUNTIME_DIR/game-pids` (`rules.lua`,
  same `is_game` test as the Gaming hold); its cgroup comes from `/proc/<pid>/cgroup`, and its
  usage from that cgroup's `cpu.stat`.

The shape: the user unit `game-fence` (`StopWhenUnneeded`) is wanted by BOTH game triggers,
`gamemode-performance` and `game-performance`, so systemd refcounts it. It starts the root
oneshot `game-fence-system` (a polkit rule lets the user start and stop only that unit), then
loops, so an app opened mid-game is fenced too. Everything is `set-property --runtime` (in
`/run`): stopping the unit releases each fenced scope, and a reboot never keeps the fence. The
quota is per scope, so two heavy apps can together pass it, still idle under the game.

With no game window `game-pids` holds one blank line, and a PID GameMode lists may already be dead.
Until 02/01/2027 either one, read last, ended the script under `errexit`: the unit failed at every
launch before the first window and at every game exit (14 times in the journal of 01 and
02/01/2027), and the apps it had fenced kept their quota and idle weight. Both are skipped now, and
the release runs on ANY exit of the script. So a launcher started under GameMode (Battle.net) holds
the fence for as long as it is open, which is the design above and not a leak.

To check it during a game: `cat $XDG_RUNTIME_DIR/game-fence.units`, then
`systemctl --user show <scope> -p CPUQuotaPerSecUSec -p CPUWeight` on one of them.

## The CPU cap: background work never past 70%

MEASURED 16/12/2026: the desk sat at 100% with a load average of 39. The top consumer was an
`ffmpeg` SSIM pass an agent had left behind in an Orca terminal: 73 minutes at ~340%, and it
would never end, since a looped still image never reaches EOF. A `next build` in the nix-daemon
took ~230% more. Idle priority and the game fence only act on WHO gets the CPU, or only during a
game, so outside a game nothing put a ceiling on work like this. `my.cpuCap` (asked for: 70%,
always) does, in `modules/nixos/hardware/cpu-cap.nix`:

- **`system-capped.slice`**, under `system.slice` so the fence still idles it during a game,
  with `CPUQuota = percent x threads` (840% here). The nix-daemon and every Docker container
  (`cgroup-parent`) run in it and share that one ceiling.
- **The Orca terminal slices** (`orca_ptys_<daemon id>.slice`, where agents run their commands)
  each get the same `CPUQuota`. The name changes with every Orca daemon start and uses
  underscores, so no prefix drop-in matches it: the user path unit `cpu-cap-orca` watches
  `$XDG_RUNTIME_DIR/systemd/transient` and caps each new one once. The service has no start limit:
  at the default of 5 in 10 s a burst of terminals failed it, the path unit went down with it,
  and later slices ran uncapped (seen on 21 and 23/12/2026).

The session stays uncapped on purpose: Hyprland, the shell, apps and games keep every thread,
so a job inside the ceiling can never freeze the desktop. A hard cap is a fixed cost: a build
takes up to 30% longer even on an idle machine.

To check it: `systemctl show system-capped.slice -p CPUQuotaPerSecUSec` (8.4 s) and
`systemctl --user show 'orca_ptys_*.slice' -p CPUQuotaPerSecUSec`.

## The user-side effects: `power-profile-sync`

A user unit (`default.target`, so it works over SSH too) runs `gdbus monitor` on ppd's object and
calls `power-profile-apply` on every `ActiveProfile` change and every time ppd (re)appears on the
bus, which covers its own start. Event-driven, no polling. The apply, serialized by `flock`:

- **SignalSift**: `signalsift profile set balanced|gaming|eco`, the app's own interface. `gaming`
  keeps the API and light collection and stops transcription and inference; `eco` stops all
  background work. The app kills a running heavy job with its process group and keeps what it
  already transcribed (its `docs/benchmarks/whisper-arc-b580.md`), so nothing is lost. The
  profile lives only until the daemon restarts, so `signalsift.service` gets an
  `ExecStartPost=-power-profile-apply --signalsift-only` that re-applies it, retrying for 10 s
  while the daemon comes up.
- **llama-swap**: in Gaming and Eco, `POST /api/models/unload` stops every loaded model, which
  frees its VRAM. It never blocks the API: Duo's next run simply loads the model again. Its VRAM
  no longer competes with a game. (Until 12/12/2026 this was Ollama's `keep_alive: 0`.)

The outcome of each apply lands in `$XDG_RUNTIME_DIR/power-profile.json` (profile, SignalSift
result, llama-swap result under `llm`, time), which the NixOS Center reads, and in the journal:

```sh
journalctl --user -u power-profile-sync -b
cat "$XDG_RUNTIME_DIR/power-profile.json"
power-profile-apply                          # re-apply by hand, idempotent
```

TESTED on 18/10/2026 before any switch, with `powerprofilesctl` and `signalsift` stubbed and the
real Ollama API: `power-saver` gave `eco (ok)` and `unloaded 0`; a refusing SignalSift was retried
10 times and recorded as `failed: error: connection refused`; `--signalsift-only` kept the previous
Ollama result.

TESTED live after the switch, the same evening: `powerprofilesctl set power-saver` moved EPP to
`power` and the sync recorded `eco (ok)`; starting `gamemode-performance` from the user manager
was allowed by polkit, showed the hold (`performance`, `GameMode`) and EPP `performance` with
SignalSift on `gaming`; stopping it returned to `power-saver`, NOT to balanced, with EPP `power`
and SignalSift back on `eco`.

**A switch does NOT reload a running gamemoded.** It reads `/etc/gamemode.ini` at its own start,
and NixOS restarts no user unit on activation. MEASURED on 18/10/2026: the instance from before the
switch still had the old config, so `gamemoderun` raised the GOVERNOR to `performance` (EPP
`performance` with ppd still reporting `balanced` and no hold), the exact second owner this setup
removes. And it was allowed: polkit reads the group from `/etc/group`, so the new `gamemode`
membership counts for the helpers before any re-login. After `systemctl --user restart
gamemoded` (no game running), `gamemoderun sleep 8` gave the hold (`performance`, `GameMode`),
governor still `powersave`, SignalSift `gaming`, and on exit `balanced` again, with no polkit
error. So after a switch that touches `programs.gamemode`: restart gamemoded with no game open,
or log in again.

## The LG at 60 Hz in Eco: an experiment, not wired

The LG offers 1920x1080 at 60 Hz (`hyprctl monitors`), and a lower refresh lowers the GPU's work
for that output. It is NOT automated, because the repo's history with this panel is DisplayPort
link loss, a panel DDC cannot wake, and black screens under Sunshine (see
[monitors](monitors.md) and [backlight](../desktop/backlight.md)), and because Hyprland 0.55 killed `hyprctl
keyword`, so a runtime mode change needs `hyprctl eval` on `hl.monitor`, untested here. The
experiment, by hand, with nothing streaming:

1. Read the board power for 60 s at 143.98 Hz (the command in
   [the baseline](power-and-memory-baseline.md#pending)).
2. Switch the LG to 60 Hz through the Lua API, keeping `transform=1` and its position, and read
   the board power again for 60 s.
3. Switch back and check `hyprctl monitors` shows 143.98 Hz, the same position and transform.

Only a measured saving with a clean way back earns it a place in the Eco apply.

## The power log: what is measured, and what is not (19/10/2026)

`modules/nixos/hardware/power-log.nix`. A root timer every minute appends one line to
`/var/lib/power-log/YYYY-MM.csv`. It reads CUMULATIVE energy counters, so each line is the exact
average over its interval and no burst between samples is lost. A first sample, a new boot or a
gap over 10 min writes nothing (there is no interval to report).

| Column                                                | Source                                                                | Kind                           |
| ----------------------------------------------------- | --------------------------------------------------------------------- | ------------------------------ |
| `cpu_package_w`, `cpu_cores_w`                        | RAPL `package-0` and `core` (root-only, which is why it runs as root) | measured                       |
| `gpu_board_w`                                         | `xe` hwmon `energy1` (`card`): the WHOLE B580 board                   | measured                       |
| `gpu_chip_w`                                          | `xe` hwmon `energy2` (`pkg`): the GPU package only                    | measured                       |
| `measured_w`                                          | CPU package + GPU board                                               | a measured FLOOR, never the PC |
| `wall_w`                                              | empty: there is no meter                                              | see below                      |
| `gpu_render_idle_pct`, `gpu_media_idle_pct`           | GT0/GT1 `idle_residency_ms`: the time in RC6                          | context                        |
| `cpu_busy_pct`, `profile`, `cpu_c`, `gpu_c`, `nvme_c` | `/proc/stat`, ppd, coretemp, `xe` pkg, NVMe                           | context                        |

Checked on 19/10/2026 that this board has no other source: no PSU telemetry on USB, no UPS, no
`/sys/class/power_supply`. The board, RAM, SSD, fans, the PSU's own loss and the monitors have no
sensor. So the macro view needs ONE outlet meter with a local API (a smart plug with energy
metering, read over the LAN); its reading becomes `wall_w`, and the unmeasured remainder is
`wall_w - measured_w`. Until then the log is the micro view and a floor, and says so.

```sh
power-report        # the last 24 h: averages, kWh, by profile, by hour of the day
power-report 168    # the last week
```

First readings, 19/10/2026 around noon, the desktop IN USE (Zen, VS Code, Discord, Spotify and an
agent's terminal): CPU package 38 to 48 W at only 4 to 10% busy, the cores alone 25 to 33 W, the
GPU board 43 to 48 W. The cores sat at 4.2 GHz and spent 57% of their idle time in C1, against
18% each in the two deep states, under ~20 800 interrupts/s (14 000 of them local timers, ~1 200
per core): apps waking the CPU, not a BIOS limit, since `CPU C-states` and `Package C State
Limit` both read Auto (255) in `CpuSetup` and the deep states are in use. An A/B on the same use:
three minutes of Eco gave a CPU package of 33 to 35 W (cores 19 to 21 W) at 7.7 to 8.3% busy,
against 43 W (cores 29 W) for Balanced at 7%, so about 8 to 9 W or ~20% off the CPU, and nothing
off the GPU, as expected from a profile that only moves EPP. The load drifted between minutes, so
it is an indication, not a benchmark. The `profile` column is read at the END of each interval.

A trap for anyone measuring by hand: Claude Code's spinner and streaming output repaint the
terminal, which wakes the GPU at the monitor's refresh rate. MEASURED 19/10/2026: render idle 0%
and 50 W on the board while an agent ran its commands, 50% and 43 W a few minutes later. Idle
readings belong to this log, taken while nobody is at the keyboard.

## The t480s: Balanced on AC, Balanced or Eco on battery (`hosts/t480s/power.nix`)

| Situation                       | Profile                                    | Blur and shadow |
| ------------------------------- | ------------------------------------------ | --------------- |
| AC, idle or not                 | `balanced` (EPP `balance_performance`)     | on              |
| Battery, in use                 | `balanced` (EPP `balance_power`)           | off             |
| Battery, idle for 5 min         | `power-saver`, back to `balanced` on input | off             |
| Battery at 25% or less          | `power-saver` until a plug, or 30%         | off             |
| A game window or GameMode, both | `performance`, over all of the above       | by the source   |

The blur half is [theme.md](../desktop/theme.md#no-blur-on-battery).

### On battery: Balanced in use, Eco when idle or low

`my.power.balancedOnBattery` (23/12/2026, asked for: fluid in use, the most saving when not). It
refines the Eco hold described in the next section, which is what a host without it still gets.

**Why Balanced.** MEASURED on this laptop on battery, 23/12/2026, alternating 48 s phases under a
light load (22 to 40% busy), the power read from `battery_power_now`:

| Profile       | EPP             | Power            | A fixed CPU burst, median | Highest clock     |
| ------------- | --------------- | ---------------- | ------------------------- | ----------------- |
| `power-saver` | `power`         | 11.08 W, 10.57 W | 540 ms, 709 ms            | 900 MHz           |
| `balanced`    | `balance_power` | 10.38 W, 10.89 W | 261 ms, 264 ms            | 2211 and 2300 MHz |

So bursts are about 2 to 2.7 times faster with no visible cost in power at a light load. It says
nothing about the cost under a HEAVY load, which was not measured. ppd is battery-aware here: the
same `balanced` writes `balance_performance` on AC and `balance_power` on battery.

How it works, all in `power.nix`:

- **Balanced is the base, not a hold**: ppd takes holds for `performance` and `power-saver` only. So
  the watcher runs `powerprofilesctl set balanced` on battery, as it sets `acProfile` on AC, and
  then starts the hold the moment calls for. `set` drops every hold, so it runs only after UPower
  answered for certain, and never while a game holds `performance`.
- **`power-idle` marks the session as idle**, on any source. hypridle starts and stops it, and
  `power-idle-eco` hangs from it. The hold is skipped on AC and ended by a game, so without the mark
  an unplug or a game's end could not know the session was idle. The hold is refused
  without the mark (`Requisite`), so a race with the resume cannot leave Eco on in use.
- **The low battery** is `power-battery-eco`, at `my.power.lowBattery.enter` (25) and released at
  `.leave` (30). The charge comes from UPower's `DisplayDevice`, by its D-Bus signals; the mark
  is `~/.local/state/power-battery-low`, so a reboot at 27% stays low.
- **The watcher acts when the SITUATION changes**: the source, low or not, and which ppd is running.
  A profile picked by hand on battery therefore stands through idle and through the percents, until a
  plug, an unplug, a login, a crossing of 25 or 30%, a ppd restart or the end of a game.

Things to know:

- A game beats a low battery, as it already beat Eco. Its end puts the right hold back.
- Charged above 25% but under 30% while off, the laptop comes up on Eco: the mark is only cleared
  by a watcher that sees AC or 30%.
- Every account's session runs its own watcher, and polkit lets only the ACTIVE one switch. The one
  in the background logs `could not settle` at a plug and catches up at the next percent.
- A rebuild restarts the watcher when its unit changed (seen on 24/12/2026: the switch listed
  `power-battery-watch.service` among the user units it stopped and started), so no login is needed.
- Idleness is hypridle's, so a GNOME session gets Balanced and the low battery, not the idle Eco.

### The Eco hold (`my.power.ecoOnBattery`)

A third automatic hold (16/12/2026), offered by
`power.nix` and turned on only by the laptop: the user unit `power-battery-watch` reads UPower's
`OnBattery` at start and on every change (`gdbus monitor`, the GPU watcher's pattern), and starts
`power-battery-eco` (`--reason Battery --appid battery`) off AC and stops it on AC. It obeys the
same game rule as the idle hold: an `ExecCondition` skips it under a performance hold, and both
game units stop it before holding. When the game ends, their `ExecStopPost` restarts the watcher,
whose start applies the current source again, so a game started on battery ends back on Eco.

The watcher also follows ppd appearing on the bus, because a ppd that starts late or restarts has
no holds. Seen in the journal on 22/12 and 23/12/2026: at boot the hold failed with `The name is not
activatable`, ppd not being up yet, and nothing tried again until the next plug or unplug. A
refusal is tried 5 times, seconds apart, then logged.

### On AC: Balanced, idle or not

`my.power.acProfile = "balanced"`, on the laptop only; the desk keeps Balanced and its idle Eco. It
was `performance` for one day (23/12/2026, asked for, as `performanceOnAc`) and left on 24/12/2026
because it ran the laptop hot at a light load ([the measurement](#the-t480s-heat)). A game still
raises `performance` by its own hold. Two parts, both in `power.nix`:

- **The base.** On AC the watcher runs `powerprofilesctl set` with that profile: at login, at each plug,
  when ppd appears and when a game ends. So a reboot, or a pick made on battery, never leaves AC on
  something else. A pick made ON AC still wins, until the next of those events.
- **Idle.** hypridle still starts `power-idle-eco`, but an `ExecCondition` skips it unless UPower
  says battery, and plugging in stops one already running. Unplugged while idle, the battery hold
  takes over, or under `balancedOnBattery` the idle one.

`set` drops every hold, whoever owns it. So the watcher sets only after reading a certain
`OnBattery = false`, and only when the active profile is not already the one wanted: it never knocks
out the battery hold at a boot on battery, nor a game's hold at a plug. That is why it is not a
system unit at boot, which would race the hold. ppd's `state.ini` keeps the profile until login.

`nix build .#vm-power` (`flake/vm-power.nix`) drives the real units in 7 VMs, with a fake UPower and
ppd's fake CPU driver. It does not cover hypridle itself, GameMode's unit or the real EPP.

| Drill           | What it covers                                                                                                                     |
| --------------- | ---------------------------------------------------------------------------------------------------------------------------------- |
| `plug`, `boot`  | the rule WITHOUT `balancedOnBattery`: idle, plug and unplug in each order, a game across a plug, a ppd restart, a refusal, reboots |
| `balanced`      | the same with it, plus 25% and 30%, a pick by hand, a game over low and over idle                                                  |
| `ac-balanced`   | what the t480s runs today: Balanced on AC, idle, low, a game, a pick by hand, a ppd restart and a reboot                           |
| `balanced-boot` | reboots on both sources and between the thresholds                                                                                 |
| `users`         | a second person's session on another VT, and what the first one takes over when it ends                                            |
| `effects`       | the blur and the shadow in a real Hyprland (0.57.2, software rendering): plug, unplug, `hyprctl reload` and a login on battery     |

The Center's Power tile is lit whenever the profile is not Balanced, so on the laptop it is dark only
on battery and in use.

### The t480s' heat

On 24/12/2026, a hot day, the laptop on AC sat at 80 to 97 °C at a load of about 2, with 33,588
package throttle events in 1h40 of uptime and the fan near 4,200 RPM. Two causes in software:

1. **`performance` on AC.** The EPP keeps the clock near 4 GHz for light work, where the voltage is
   highest. MEASURED on AC, alternating profiles, 11 s each under whatever the desktop was doing (so
   the load differs: read the two light rows together):

   | Profile       | EPP                   | Busy | Average | Peak  | Throttled | A fixed CPU burst |
   | ------------- | --------------------- | ---- | ------- | ----- | --------- | ----------------- |
   | `performance` | `performance`         | 60%  | 94 °C   | 97 °C | 6387 ms   | 830 ms            |
   | `balanced`    | `balance_performance` | 35%  | 80 °C   | 94 °C | 683 ms    | 1154 ms           |
   | `performance` | `performance`         | 13%  | 80 °C   | 95 °C | 757 ms    | 611 ms            |
   | `balanced`    | `balance_performance` | 19%  | 69 °C   | 74 °C | 0 ms      | 666 ms            |

2. **`throttled`'s stock file**, which nixos-hardware turns on for this model: 44 W SUSTAINED and a
   95 °C limit on AC, for a 15 W chip whose TDP-up is 25 W and whose maximum is 100 °C.

`hosts/t480s/power.nix` now writes its own limits, the same on AC and on battery: 25 W sustained,
44 W for bursts, 85 °C. They bound the heat; they do not make the light load cooler, which only the
profile does, so [AC is Balanced](#on-ac-balanced-idle-or-not) since the same day. With both live,
on AC, ten reads over 30 s at a load of 3.5: 61 to 75 °C, no throttling, the fan near 3,400 RPM.

**The cooler holds 18 W, not 25.** MEASURED on 24/12/2026 on AC, `sha256sum /dev/zero` on the 8 threads
for 90 s, the RAPL counter over seconds 65 to 85: 18 W at 85 °C, the fan at 4,294 RPM, the forecast
outside at about 31 °C (the room was not measured). Nearly idle it read 4 W at 54 °C. So on a hot day
the 85 °C limit acts before the 25 W one. That is about 3 °C per watt over the outside air: not a
failed cooler, but dust or old paste may be costing some of it. Repeat the same load after a cleaning
to know.

Not done: an undervolt. Others run this chip near -100 mV, but the stable offset is each chip's own,
and a wrong one is a crash or silent corruption.

### The lid

Asked for on 24/12/2026, so the laptop stays reachable by SSH while plugged in at another house: a
suspend drops the Wi-Fi and the tunnel, and nothing can wake it from outside.

| Lid closed           | What happens                                                         |
| -------------------- | -------------------------------------------------------------------- |
| On AC                | the session locks, the machine stays up                              |
| On battery           | suspend, locked first                                                |
| Unplugged while shut | suspend about 5 s later                                              |
| An external display  | nothing on either source, logind's default (`HandleLidSwitchDocked`) |

- **`lock`, not `ignore`**: with no suspend to lock for, a shut laptop would sit unlocked until the
  5 min idle, or for good with the Idle tile off.
- **Neither lock depends on the Idle tile**: `lockscreen-on-request` answers both, and holds the
  suspend until the screen is locked. Until 26/12/2026 hypridle did it, so with the tile off a lid
  shut on AC locked nothing ([lockscreen](../desktop/lockscreen.md#two-hypridles-asked-to-lock-and-idle)).
- **`lid-recheck`**: logind picks the lid's action again only when some event wakes it (read in
  `logind-button.c`, systemd 262.2), and it does not watch the plug. Without the udev rule, a laptop
  shut on AC and then unplugged could go into a bag awake. The unit makes one call to logind.
- **Idle on AC**: GNOME and GDM's login screen may suspend an idle machine by themselves, lid or no
  lid, so a dconf default turns that off on AC only. Either person can still change it in GNOME.

The power button, and the Center's suspend, still suspend on AC.

### What the laptop does not run

Measured on battery 21/12/2026: idle at ~6.6 W, a 1080p60 HEVC Moonlight stream of the desk at
~11 W, Moonlight at ~21% of one core (VAAPI, iHD). The laptop turns off what only the desk needs:
Orca's login autostart (it idled at ~40% CPU) and SignalSift. It adds `nm-applet` instead, for
hotspots and public Wi-Fi, started with `--indicator` (`xsession.preferStatusNotifierItems`): the
bar's tray shows StatusNotifierItems only, so without the flag the icon ran and never showed
(21/12/2026). `nm-connection-editor`, the network pill's right click, comes with the bar on both
machines.

### The charge thresholds

The laptop's BAT0 is 254 cycles old and holds 49.6 of its 57.0 Wh design, 87% (MEASURED
16/12/2026, `/sys/class/power_supply/BAT0`). It shipped charging to 100% (`charge_control_*`
at 0/100), and it lives on the desk plugged in. A udev rule sets thinkpad_acpi's thresholds to
75/80 each time BAT0 appears: it charges only below 75% and stops at 80%, the usual Li-ion
trade of a fifth of the range for a slower wear (reasoned, not measured here). For a trip,
`battery-trip on` charges to 100%: it sets the thresholds to 95/100, since raising only the end
leaves the start at 75%, below which alone the charger turns on. It first wrote the firmware's
0/100, and on 21/12/2026 that read back as 0/80, the charger idle at 80% on AC; 95/100 read back
as written and the charger started within 2 s. `battery-trip off`, or the next boot, is 75-80%
again. On the 11 W stream that is ~4.5 h instead of ~3.6 h.

## RGB

Not part of any profile. The LEDs are already driven by OpenRGB (the GPU's colour and the peripherals' declared look), and
the gain is too small to justify a second writer of their state.

## Rejected

- **TLP, auto-cpufreq, tuned**: a laptop's battery policy, or a second owner of the same EPP.
- **Fixing GameMode's governor change alone**: it would work, then fight ppd's EPP writes.
- **A profile daemon of our own**: ppd already owns the state, the D-Bus API, the polkit gate
  and the hold semantics.
- **ASPM overrides (`pcie_aspm=force`, `pcie_aspm.policy=powersupersave`)**: the B580 is known
  to idle high without ASPM L1 on some boards, but forcing it globally risks link instability
  on every PCIe device, and nothing here can read the link state without root (`lspci -vv` is
  not installed). Measure first, see [the baseline](power-and-memory-baseline.md).

## Checking it

```sh
powerprofilesctl                     # the active profile and every hold, with its reason
powerprofilesctl list-holds          # during a game: performance, reason GameMode
cat /sys/devices/system/cpu/cpufreq/policy0/energy_performance_preference
journalctl --user -u gamemoded -b | grep -iE 'govern|Not authorized'   # must be quiet
systemctl --user status gamemode-performance
```

## Rollback

- Everything: delete `./power.nix` from `modules/nixos/hardware/default.nix` and the
  `custom.*`/`desiredgov` lines in `steam.nix`; EPP goes back to the kernel default, and
  `power-profile.nix` turns itself off (it is gated on ppd).
- Only the side effects: delete `./power-profile.nix` from `modules/home/services/default.nix`.
  SignalSift then stays on its config's profile and llama-swap on its own `ttl`.
- Only the automatic mode: delete the `power-idle-eco` listener in `lockscreen.nix` and the
  game-window block in `rules.lua`; GameMode's hold stays.
- Only the laptop's Balanced on battery: drop `balancedOnBattery` in `hosts/t480s/power.nix`, and Eco is
  held on battery from the unplug again.
- `performance` on the laptop's AC again: `acProfile = "performance"` in `hosts/t480s/power.nix`, at the cost in
  [heat](#the-t480s-heat).
- Only the GPU half: delete `systemd.services.power-profile-gpu` in `power.nix`, then
  `echo base | sudo tee /sys/class/drm/card0/device/tile0/gt*/freq0/power_profile` and write the
  floors saved in `/var/lib/power-profile-gpu/` back to `min_freq` (or reboot).
- Stuck on `performance` or `power-saver` (should not happen): `powerprofilesctl list-holds`
  names the unit; `systemctl --user stop gamemode-performance game-performance power-idle power-idle-eco power-battery-eco`,
  or pick a profile by hand, which drops every hold.
