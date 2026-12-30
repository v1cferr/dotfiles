# The backlight, over DDC/CI

`modules/home/desktop/backlight.nix`. Both panels are held at ONE declared brightness and ONE white point,
set through DDC/CI instead of through the OSD's buttons.

## What made this possible, and what it explains

The August attempt at a real backlight curve was reverted because the OTHER screen of the time, a
TV on HDMI, does not speak DDC/CI at all. That screen left the desk in 09/2026, and both panels
that replaced the pair answer:

```text
Display 1  card0-DP-1  AUS:XG27ACS:TCLMTF117031
Display 2  card0-DP-2  GSM:LG ULTRAGEAR:307AZQV4Q196
```

Reading them the first time also settled an older complaint. The blue light filter looked like it
was skipping the LG, and the CTM was reaching it the whole time (`drm_info` proved the matrix was
on both CRTCs). The panels were simply starting from different places:

|              | brightness | white point |
| ------------ | ---------- | ----------- |
| ASUS XG27ACS | 45         | 6500 K      |
| LG UltraGear | 100        | **10000 K** |

10000 K is not even in the LG's own capabilities string, which lists 5000/6500/7500/8200 plus sRGB.
It is an OSD picture mode reporting a value outside the MCCS set. A warm matrix applied on top of a
10000 K panel at full brightness does not look like the same matrix applied on a 6500 K panel at
45%, which is why the filter read as broken on one screen.

## Why it needs no root

The `/dev/i2c-*` nodes are `root:root 0660`, and the session still reads and writes them, because
logind puts an ACL for the seat's user on them. That is the same mechanism `/dev/uinput` uses for
Sunshine. No `i2c` group, no udev rule of our own, no sudo.

## The retry is not defensive programming, it is a known race

The ACL appears when the session takes the seat. A unit that starts before that can write to no
bus at all. `backlight start` retries up to ten times, two seconds apart, and gives up quietly: the
same shape of boot race the mouse's DPI had, and the same answer.

## The bus is read from the kernel, never detected

`/sys/class/drm/card*-<connector>/ddc` is a link to the i2c bus of that connector, so the connector
from `my.monitors` (rule 11) IS the address. Until 30/12/2026 the script ran `ddcutil detect` to map
connectors to ddcutil's own display numbers, which costs about 1.5 s by itself.

## The cost, measured

On 30/12/2026, writing the level each panel already had: 100 to 186 ms for one panel, 164 ms for both
in parallel. The run with `detect` and the panels in turn was about 2.9 s.

## The command

| Command             | What it does                                                          |
| ------------------- | --------------------------------------------------------------------- |
| `backlight sync`    | applies what should be on now, and touches nothing if it already is   |
| `backlight set <N>` | holds a level, 5 to 100, until 6:00                                   |
| `backlight auto`    | lets the hand's level go and returns to the curve                     |
| `backlight start`   | the session's and the timer's: always writes, the white point too     |
| `backlight locked`  | the lock's                                                            |

**The brightness slider of the NixOS Center is this lamp since 30/12/2026**, no longer hyprsunset's
gamma. The gamma multiplies the picture: below 100 it takes contrast and leaves the lamp burning,
above 100 it clips the highlights. The owner had it at 117 over a lamp at 15. The keys (SUPER+Vol)
stay on the gamma: they repeat while held, and a write to a panel is a command, not a frame.

A level set by hand lasts until `my.nightLight.endsAt` (6:00), the same rule and the same option as
the [night light's color](hyprsunset.md). The slider writes when the hand rests for 200 ms, not along
the drag. The wish is saved before the lock is taken, so five calls at once made one write, not five.

## The curve, and where its times come from

The lamp walks the day: 45 in daylight, easing from 18:00, down to 15 in the small hours. Those
levels are declared here, one line per moment where the LIGHT changes, and a moment with no line
carries the previous one forward.

**The TIMES are not declared here, on purpose.** They are read from
`my.nightLight.curve` ([hyprsunset.md](hyprsunset.md)), and the timer's `OnCalendar` is the night
light's own. The day's rhythm exists once
(rule 11), so moving "arriving from work" in that list moves the lamp with it. That coupling is
the point: it is one life, not two schedules.

What is NOT shared is the level itself. Colour temperature and luminance are two physical
quantities with independent curves, and the only reason one number (`gamma`) used to stand in for
both was that the lamp could not be reached.

The level that was last applied is kept in `$XDG_RUNTIME_DIR`, and a `sync` that computes the same
value exits before touching i2c. The timer runs `start`, which always writes: it holds the white
point as well, thirteen times a day.

The table WRAPS past midnight: the awk default is the last row of the day, so a tick at 00:30,
before any row matches, gets 23:30's level instead of falling back to daylight.

## One number, two panels

The same number is not the same light: the ASUS is 350 nits typical (reviews measured 390 to 440 at
100) and the LG 300. Every level here, the slider's and the curve's, is in the ASUS's numbers, and
the script converts it for the LG, in the panel itself and never in the picture.

**Matched by eye on 30/12/2026**, both screens white with no filter and no gamma, the ASUS held and
the LG adjusted until it looked as bright. Twice per level, from below and from above, since the eye
stops early on the way:

| ASUS | LG from below | LG from above | Mean, declared |
| ---- | ------------- | ------------- | -------------- |
| 15   | 13            | 29            | 21             |
| 60   | 71            | 98            | 85             |

The line through the two means is almost exactly 1.4 times the ASUS's number. The spread between the
two directions is wide, so this is a match by eye, not a measurement; a colorimeter would settle it.
Two points and not one offset, because panels differ in slope and floor and an offset is right at one
level only. Past ASUS 71 the LG is at 100 and stays behind.

## Low while the screen is locked

Since 21/10/2026 the lamp follows the lock. On these LCD panels a darker image saves almost nothing:
the backlight burns the same behind black. So when `lockscreen.service` starts it pulls in
`backlight-locked.service` (its `WantedBy`), which drops both panels to `lockedLevel` (10); the
unit `BindsTo` the lock, and its `ExecStopPost` runs `backlight sync` the moment the lock
exits, putting back the level a hand set or the curve's for that hour. `BindsTo` and not `PartOf` for the reason in
[zen.md](../apps/zen.md): the lock ENDS by itself on unlock, and only `BindsTo` follows that.

An unlock within the DDC write (~3 s then; right after login, say) stops the unit while it is still
starting. Until 02/11/2026 that killed the write, left the unit failed, and skipped
`ExecStop`, which runs only for a unit that finished starting: the panels could stay low until the
curve's next change. Now the write is `-`-prefixed, so the kill is not a failure, and the restore
is `ExecStopPost`, which runs either way (both checked on throwaway user units).

While the lock holds, a tick of the curve's timer would raise the panels again, so the script
wants `lockedLevel` for as long as `backlight-locked` is active, whatever asked it. The coupling lives in `backlight.nix`, as Zen's lives in `zen.nix`: the lock does not
need to know about the panels. It changes brightness (VCP 0x10) only, the same call the curve makes
every day; never the power state (0xD6), which takes the LG down until its physical button.

NOT measured yet: the watts it saves (the panels have no sensor; a wall meter would tell).
