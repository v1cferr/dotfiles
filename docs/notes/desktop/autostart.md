# The autostart panel, and Spotify's 4145 restarts

`modules/home/desktop/autostart.nix`. What OPENS along with the graphical session, in a single place. Edit
true/false in the panel plus `rebuild`. It mirrors the idiom of `modules/nixos/services/toggles.nix`
(`mkEnableOption` plus a gate), but for GUI APPS.

## The index: what comes up at boot lives in three places

| Place                    | For what                                                                                              | Why separate                                                                                             |
| ------------------------ | ----------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| `my.autostart` (here)    | GUI apps with no service of their own: Discord, Orca, Spotifast, LocalSend, ZapFast                   | LocalSend has a NixOS module, but only for the package and the firewall; what BRINGS IT UP is this panel |
| `my.services.<n>`        | real services with a module or daemon (dropbox, jellyfin, llama-swap, sunshine, restic)               | keys in `modules/nixos/services/toggles.nix`, values in `hosts/<host>/services.nix`                      |
| `hypr/lua/autostart.lua` | session infrastructure that NEEDS the compositor's `exec-once`: the lock, quickshell, wl-clip-persist | only the compositor knows the right moment                                                               |

The lock is the interesting case: the TRIGGER is still the `exec-once`, but the lock itself is a
unit (`lockscreen.service`, see [`lockscreen.md`](lockscreen.md)), so boot, idle and the bar's button
all go through the same owner.

## Why a service and not `exec-once`

`exec-once` does NOT restart if the app dies. A systemd service does.

`Restart=on-failure` on purpose: a crash comes back, but CLOSING it by hand respects the decision.
With `always` you would not be able to close the app, since it would come back in seconds. (The
opposite call is made in [`dropbox.md`](../apps/dropbox.md), and for a stated reason.)

## The Spotify incident, and the correction it forced

A previous version of this comment said "(Electron exits with 0 when you close it)", and it WAS
FALSE, at least for Spotify, which is not Electron but CEF.

What actually happens, MEASURED: `bin/spotify` moves the real process into a scope of its own
(`app-org.chromium.Chromium-<pid>.scope`, OUTSIDE the unit's cgroup) and the process systemd
follows EXITS WITH 1, always, even when the app came up perfectly.

The result with `Restart=on-failure`: systemd reads "it failed", restarts in 5 s, the new launcher
finds the live instance, prints "Opening in existing browser session", MAKES THE WINDOW SHOW UP and
exits 1 again. An infinite loop. Measured in one day's journal: **4145 restarts**, ~200 ms of CPU
each, and the Spotify window popping up on the screen by itself, which is how the problem showed
up at all.

Two defenses came out of it:

1. **`successExit` per app.** For Spotify, exiting 1 IS the normal path, and declaring that makes
   the unit finish clean instead of "failed", so it does not restart. The price, stated explicitly:
   a crash with code 1 does not come back either. Acceptable because, having escaped the cgroup,
   systemd ALREADY does not supervise the real process. The unit here is a launcher, not a
   supervisor, and it is honest to say so.
2. **`StartLimit` on ALL the units**: at most 3 starts in 5 min. If this ever goes back into a
   loop, the unit DIES and stays visible in `systemctl --user --failed`, instead of running 4145
   times in silence. The root cause of the damage was not just the exit code, it was that there was
   no limit at all: with `RestartSec=5` it made 2 starts per 10 s, always under the default
   `burst=5`, so the factory brake never got to act.

## Background, and why a rebuild does not touch them

Every app launches with its tray-only flag, so login opens no window. The other way a window
jumped up was the 08/11/2026 rebuild: the switch started the new units while Discord and ZapFast
were already open, the second launch handed off to the live instance, and that instance RAISED
its window. `X-SwitchMethod = "keep-old"` keeps a changed unit's running process, so the new
definition applies at the next login. A brand new unit is still started once by the switch.

`keep-old` was not enough, and Discord kept jumping up on EVERY rebuild. The reason, measured:
Chromium-based apps (Discord) move their own process into an `app-<name>-<pid>.scope`,
so the unit's cgroup empties within 2 s and the unit reads `inactive`. Home Manager's switch
starts every inactive unit a target wants, so each rebuild launched a second instance, which
handed off to the live one and raised its window. Two guards now:

- `RemainAfterExit = true`: the unit stays `active (exited)` after the launch, so the switch has
  nothing to start. Quitting the app by hand leaves it closed until the next login.
- `ExecCondition` with `pgrep -x <comm>` per app (`proc` in the table, the kernel's 15-character
  name, e.g. `.Discord-wrappe`): an app already running skips the launch as "condition failed",
  which is a skip and not a failure.

## No app without a tray flag

The rule is that login opens NO window, so an app joins this panel only with a tray-only flag.
The one exception was the ChatGPT desktop app (no tray, no start-hidden flag), hidden by the
compositor through a PID marker. It left the repo on 08/11/2026 and the marker went with it.

Orca is the second exception, by choice (09/12/2026): it has no tray-only flag on Linux, so its
window opens, but on workspace 2 and without focus, through a window rule. [Its note](../apps/orca.md)
has why no background mode exists.

## The per-app notes

**Discord**: the binary is `Discord`, capitalized, which is what its own `.desktop` uses. On since
08/11/2026, with `--start-minimized` so it lands in the tray; its own "Open Discord" startup toggle
stays Off for the same second-owner reason as LocalSend.

**LocalSend**: `--hidden` comes up WITHOUT a window, only the tray icon, which is what makes sense
for a receiver: LocalSend only RECEIVES a file if it is open, and sending from the phone cannot
require walking to the PC to open the app.

- WARNING: the bar's tray becomes the ONLY way to bring the window back. If the bar is not up, it
  keeps running invisible.
- WARNING: do NOT turn on "Autostart after login" in THE APP's settings. That writes a `.desktop`
  into `~/.config/autostart` and would become a SECOND owner of the same automation (rule 15), with
  two instances fighting over port 53317.
- The binary is `localsend_app`, and the package comes from the MODULE's option rather than
  `pkgs.localsend`: if it ever becomes `unstable.localsend` in `modules/nixos/`, the autostart follows on
  its own. It is the Spotify trap solved by construction instead of by attention.

**Spotifast**: `--start-hidden` leaves only the tray icon. The same warning as LocalSend applies:
its own "start with computer" writes `~/.config/autostart/spotifast.desktop`, a second owner, so it
stays Off in the app. It is a plain process, so it needs no `successExit`.

**ZapFast**: `--start-hidden`, the tray only. Its in-app "start with system" wrote
`~/.config/autostart/zapfast.desktop` with an `Exec` pinned to one store path and pointing at
`.zapfast-wrapped`, which skips the wrapper's `LD_LIBRARY_PATH` and dies on the next GC. Removed
on 08/11/2026 when it moved here; keep that toggle Off. On only on the desk since 18/12/2026, where the Orca bot reads its
archive: the panel's value is a `mkDefault`, and `modules/home/services/zapfast-watch.nix` turns
it on ([its note](../apps/zapfast.md)).

## Where the packages come from

`modules/home/packages.nix`, except LocalSend, whose owner is `modules/nixos/network/localsend.nix` (the nixpkgs
module ties package and firewall together). Here we only REFERENCE the binary by store path, so it
is not installed again and rule 4 holds.
