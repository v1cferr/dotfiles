# The NixOS Center: the shell's one panel, behind the logo

`modules/home/desktop/quickshell/bar/CenterCard.qml`, with the service in `Notifs.qml`, the toasts
in `notifications/` and its pages in `control/`. It is the ISLAND at its full size
([island.md](island.md#open)): the same shape that rests around the logo, grown down. A hover on
the logo or the capsule opens it, and a click, SUPER or SUPER+X pins it. The logo is its one door:
the item it kept on the bar's right for a few hours of 22/11/2026 opened the same panel from
farther away, and the owner had it removed.

It was reformulated on 22/11/2026, asked for as cleaner, more intuitive and more informative. Until
then it was seven sections of one weight in a column 867 px tall (what plays, the notifications,
five status columns, the power profile, the System row, the screenshots, the session), and the
everyday switches lived in ANOTHER panel on the bar's right, the Control Center of 12/11/2026. The
owner chose, among three structures drawn for him: tiles on top and the notifications as the body,
with no tabs; the date, the weather, the levels and the network, VPN and Bluetooth added; the
screenshots, the system's detail, the power profile and the session folded to a tile or an icon;
and the two panels made one. The references were GNOME's 2026 plan to put notifications and quick
settings in one place, macOS's Control Center, Android's shade and Noctalia's cards. With two
notifications it stands 628 px tall.

It owns no state. Every tile reads and sets the service that does, so the panel, the bar and the
island can never disagree.

## What is in it

| Part          | Holds                                                                                   |
| ------------- | --------------------------------------------------------------------------------------- |
| The title     | the NixOS logo, grown from the bar's 20 px to 44 px as the island opens                 |
| The day       | the date and the weather, the calendar's next date under them, the session on the right |
| The tiles     | four wide, each with its state written in it, and four small                            |
| The levels    | the volume, whose chevron opens the Sound page, the screen's level and its color        |
| Hardware      | nothing, until a reading passes its limit: then one amber line that says which          |
| What plays    | one row (the cover, the track, three keys, and a chevron that unfolds the media card)   |
| Notifications | last, and only when there are any: the history, newest first, scrolling past 480 px     |

The history scrolls by itself, and nothing is under it: since 22/11/2026 the session's five icons
sit small on the right of the day's line (the owner asked for them up top and for the notifications
last), and the pill that asks grows there, pushing its neighbours. The logo became the Center's
title the same day: it travels with the glass on the progress the Center shows on, from the bar's
pixel and size to 44 px at the top's middle, and back when it shuts; with a notification's card
out it stays on the bar's pixel. Both were chosen in two rounds of renders (the logo at 36, 44 or
56 px; the next date under the date or gone; the pill pushing or covering; the logo retracing its
way or fading), the recommended option each time. Traced in the harness, the logo was at 26.8 px
when the glass had come 88 px down and at 44 px from 360 px on, and retraced the same values
shutting.

## The tiles

Two sizes since 30/12/2026: what the machine is connected to, and the mode that silences it, are
wide, 52 px tall and two to a row (`widgets/WideTile.qml`); the rest is small, 36 px and four to a
row (`widgets/QuickTile.qml`).

**Wide: the disc is the switch, the rest is the page.** The disc is filled while the thing is on
and amber while it wants a look; under the name, the state is written and needs no hover. A chevron
says that the tile opens something. The network has no switch, so its icon stands with no disc;
Focus has no page, so all of it is the switch and it has no chevron. The right button opens the page
from anywhere on the tile, as it did.

**Small: an icon and a word.** The word is always the function (`Power`, `Awake`), never the state:
the color says that, and the tip in full.

| Tile      | Size  | The disc, or the click                        | Its page                                              |
| --------- | ----- | --------------------------------------------- | ----------------------------------------------------- |
| Network   | wide  |                                               | the wired links and the Wi-Fi networks                |
| Bluetooth | wide  | the adapter's switch                          | the devices, paired and in range                      |
| VPN       | wide  | connects the one used last, or takes all down | the tunnels, and Tor                                  |
| Focus     | wide  | do-not-disturb                                |                                                       |
| Power     | small | opens the page                                | the battery if any, the profiles and their last apply |
| Awake     | small | stops the idle timeouts, amber while stopped  |                                                       |
| Capture   | small | opens the page                                | the two monitors, Both, and where the shot goes       |
| System    | small | opens the page                                | the four readings, the memory, and the boot's proof   |

A tile whose hardware is not there (no Bluetooth adapter) stays, faded, and says so. The VPN tile is
absent on a host that has no `vpn` command at all (`Theme.hasVpn`, a fact the generated `shell.json`
carries), and Focus takes the whole row there.

**Why.** Until 30/12/2026 it was eight equal tiles, an icon over a word. The owner found the panel
without an accent, hard to understand and too full. Four of the eight opened a page with nothing to
say so, two were a switch AND a page, the page behind the right button, and the words mixed
functions (`Focus`) with states (`Balanced`, `Awake`). The split target is Android 16's 2x1 tile.
Eight wide tiles had been turned down on 22/11/2026 for their 36 px more; four cost the same 36 px,
which the hardware line and the empty notifications gave back.

**Not chosen**, from an interactive mockup: the same grid with only its icons and names corrected;
a row of icons over a panel that shows only what left the normal, since its controls would move; and
a tinted tile for "on", since with three of four usually on nearly all of it was blue. Noctalia 5's
sidebar of tabs was not drawn: no tabs was settled on 22/11/2026.

## The small print

Text that says something wears `Theme.colSecondaryGlass`, in the Center, its pages, its tips and the
notification cards, since 30/12/2026. `colDim`, which the next date, the labels and the captions
had, is 2.8:1 on the palette's own background, and small text wants 4.5:1. Its hierarchy is now
size and weight, as [theme.md](theme.md) already asked of anything on glass. Measured on
the captured pixels, over an opaque card: 7.6:1 or more. Over the real glass it was not measured.
`colDim` stays for what is off, muted or closed.

## The pages

What a tile has more to show takes the card's place, under a header with the way back
(`control/PageHeader.qml`). Escape leaves a page first and the panel second, every open starts on
the main view, and `qs ipc call bar centerPage <net|bt|vpn|sound|power|shots|system>` pins the
Center on one: a click on a volume or a VPN in the island's capsule does exactly that.

## The levels

`widgets/Slider.qml`: the icon outside, a 4 px track with the part set in the text's tone and a
round knob that grows from 12 to 16 px under the hand, and the value as a number on the right in
tabular figures. A drag or a click on the track sets the level, the wheel anywhere on it moves it
5%, a tap on the icon is the mute (the icon and the track are apart, so a mute never zeroes the
volume). With the keyboard, Left and Right set the level and Up and Down walk the panel.

The levels share one value column, so their tracks start and end on the same pixels, and the
volume's number carries a chevron that opens the Sound page (`more`). Until 22/11/2026 they were
tall pills filled in solid lavender with no number, the volume's shorter than the brightness's for
the chevron beside it; the owner found them heavy, uneven, numberless and roomy, and chose thin
tracks with a number among four directions (side by side, vertical beside the tiles, the pills
made lighter). Measured in the harness: both tracks from x 1042 to 1496, each row 24 px tall. The
Sound page and the media card take the same slider. The first version took the wheel through a
`WheelHandler` under the three areas that take clicks, and the wheel never reached it (the owner
found it the same day); a layer that takes no button, over the rest, has it now, and a smooth
wheel's fractions of a notch add up to a 5% step. The harness has no pointer to scroll with, so
that one was left to the owner's hand.

**An icon per level, the same at every value** (30/12/2026). The brightness wears the sun and the
color a thermometer. Until then the brightness changed icon with its level, and Material Symbols
draws `brightness_low` as a gear, while the color wore the sun whenever its filter was off: the sun
was the one that was not the brightness. The owner chose the thermometer over a moon, which the
night light shares with sleep, and a palette.

**The screen's level** is the panels' own LAMP since 30/12/2026: `Lamp.qml` over `backlight`, by DDC
([backlight.md](backlight.md)). It writes when the hand rests, and a level set by hand shows its tick
and its accent number, as the color does. Until then it was the compositor's gamma, a filter over the
picture, which is what SUPER+Vol still moves. A host without that command (the t480s) keeps
`Backlight.qml`: what `brightness-osd` (`hypr.nix`) said last, there the laptop panel's backlight, set
at most every 80 ms. That script answers over a quiet IPC, so a level set by hand shows no OSD.

**The screen's color** is the third line since 30/12/2026, `NightLight.qml` over `night-light`
([hyprsunset.md](hyprsunset.md)). The owner chose it, in an interactive mockup, over the same line
with a page of presets behind it and over a Display page holding brightness and color, as macOS has.

- Its track is a SCALE, warm to neutral, with nothing filled: a color has no empty and no full.
- The scale is even in mired (`data/WarmthMath.qml`), the unit in which equal steps look equal. That
  gives 2000 to 3800K, where the evening happens, two thirds of the track; in kelvin it had 40%.
- A color set by hand shows its number in the accent and a tick where the curve is. A click on the
  number returns to the curve; the icon turns the filter off and back on.
- The line appears once `night-light` has answered, so a shell without it shows two levels.

Rendered on 30/12/2026 in the headless harness, held, on the curve and off. The drag, the wheel and
the clicks were left to the owner's hand.

## Network

The Network page reads NetworkManager through `Quickshell.Networking`, which the shell had never
used: until 12/11/2026 the link was an `nmcli` poll, and there was no way to pick a network. It
lists the wired links (the cable, the connection, the link speed) and, where the machine has a
Wi-Fi device, a switch and up to eight networks: the connected one first, then the saved ones, then
by signal. A click connects a saved or an open network and disconnects the connected one. One that
needs a password opens a field under its row; Enter hands the password to NetworkManager and the
field forgets it. The scan runs only while this page is on screen. The row at the foot opens the
link's own panel, with the rates, the latency and the speed test, which did not move.

## Bluetooth

The Bluetooth page reads BlueZ through `Quickshell.Bluetooth`. `MY DEVICES` are the paired ones,
each with its state (connecting, connected with its battery when the device reports one, not
connected); a click connects or disconnects. `IN RANGE` are devices that are not paired and said
their name; a click pairs, and Blueman answers any prompt, since it stays the pairing agent.
Discovery is switched on when the page opens and off when it closes or the panel does: nothing
scans in the background. `Bluetooth manager` hands over to Blueman.

## Sound

The Sound page lists the outputs and the inputs, the one in use carrying a check; picking one sets
`Pipewire.preferredDefaultAudioSink` or `Source`. Under the inputs, the microphone's level and its
mute; then one slider per app that is playing. Pipewire reports a node's audio only while something
tracks it, so the app streams are tracked only while this page is the one on screen. `Mixer` hands
over to pavucontrol.

## VPN

The `vpn` CLI's JSON says connected or not, nothing else, and its `connect` returns as soon as the
unit starts. The bar now keeps a phase per tunnel on top of it (`vpnPhase` in `Bar.qml`):

| State         | When                                                                                      |
| ------------- | ----------------------------------------------------------------------------------------- |
| Off           | no tunnel and nothing asked                                                               |
| Connecting    | from the command until the tunnel exists                                                  |
| Connected     | the CLI's own test: the unit is active AND the interface is there                         |
| Disconnecting | while the command runs                                                                    |
| Error         | 45 s passed with no tunnel (the CLI's own patience); the text is `vpn diagnose`'s verdict |
| Unknown       | the `vpn` command did not answer                                                          |

A unit that is merely active never reads as connected. No privilege was added: every action is the
CLI's, under the polkit rule that already let the user start the two units. The tile's switch
connects the VPN used last, or takes every tunnel down.

## Do-not-disturb, the session and its commands

**Do-not-disturb is a tile, never only a word.** A bell when off, a struck one on a filled disc when
on, and that is the one place that says it: the notifications' own line, which repeated it in place
of the count, says the count alone since 30/12/2026, and is not there at all with none. The tile's
tip reads `Do Not Disturb / Enabled / Click to disable`, its title also the accessible name
(`widgets/WideTile.qml` on `widgets/GlassTip.qml`, the shell's glass card,
since Qt's native tooltip drew a light box off the theme), so a control shown only as a glyph still
says what it does. The state
**persists across restarts of the shell**: two keys in `Quickshell.statePath("notifs.json")`, read
synchronously at startup so a notification in the first instant cannot slip past a saved DND. It is
state, not configuration (rule 6), and it needed no daemon. Tested on 17/10/2026 through
`qs ipc call notif dnd`: the file went `false`, `true`, `false`.

**The three actions that end the session ask first, in place** (22/11/2026). A click on Log out,
Reboot or Shut down turns the icon into a pill in the row itself, with its name and a ring that
empties in 4 s; a second click on the pill is the yes. Lock and suspend run at
once, since each is undone by coming back to the keyboard. Details in
[the confirmation](#the-confirmation).

**The commands are the power menu's, unchanged** (they live in `power/PowerMath.qml` now), with the same reasons: the lock starts
`lockscreen.service` before marking the `LockedHint` (`loginctl lock-session` alone only emits the
signal), logging out is the host's `session-logout` (on the desk, a fresh autologin through greetd)
or else `loginctl terminate-user`, because greetd starts a bare Hyprland. The history of each is in
[bar.md](bar.md#the-power-menu) and [lockscreen.md](lockscreen.md).

## The confirmation

`Power.qml` owns the five actions (six until 22/11/2026, when Darken left unused); the Center's
foot and `qs ipc call power ask <key>` only request them. The rules it keeps:

- **One command at a time.** The state machine is pure (`power/PowerMath.qml`, phases `idle`,
  `confirm`, `busy`, `handoff`, `error`) and `quickshell/tests/tst_power.qml` covers it: a double
  confirm never runs twice, a running command cannot be cancelled into a lie.
- **The exit code is read.** The old footer fired the command and closed the panel. Now a non-zero
  exit shows the command's last stderr line, so a poweroff held by a logind inhibitor or a suspend
  that failed says so, on the line over the row, for any of the five.
- **No fake progress.** When reboot or shut down is accepted the line says `Restarting…` or
  `Shutting down…`, static, and the OS takes over. If nothing happened after 90 s (a delay
  inhibitor), it turns into an error instead of waiting forever.
- **The icon becomes the question** (22/11/2026). Asked for first as "click once, confirm?, click
  again", then as cleaner and more modern than that. Before, the card itself turned into the
  question, with Cancel and a red button (22/10/2026), and before that it was a separate dimmed
  window; for a few hours a line of text over the row did it. Now the icon grows into a red pill,
  on a spring damped not to pass the row, with its name (`Shut down`) and a ring that empties
  (`widgets/ArmRing.qml`); its neighbours narrow to make room. Going, the same pill says
  `Shutting down…`; failed, it says `Failed`, its tip says why, and a click closes it. Asking
  again while it asks IS the answer, in the state machine itself, and asking for another one
  moves the question there, with its own 4 s. The patterns compared were inline confirmation
  (Zapier, Filament), hold to confirm (motion.dev, the Apple Watch) and undo after the fact
  (Gmail, GNOME's shutdown); the owner chose the first.
- **Not the second half of a double click.** The same icon asked again within 400 ms of arming is
  ignored (`Power.armGap`).
- **Every other way out is a no.** Escape, a click on Lock or Suspend (which then does not run), the
  ring running out (`Power.armLife`, 4 s), and closing the Center, by a click outside, the logo, or the pointer leaving
  one opened by a hover. Nothing confirms by going away.
- **It comes to you.** A question over IPC, or a failure of an action that closed the Center
  (suspend), fires `Power.attention`, and the Center opens itself on the main monitor through the
  same path as `qs ipc call notif toggle`.
- **Motion** is the Center's own: no new animation.

Tested on 22/10/2026 with the whole shell in a headless sway, `hyprctl` stubbed out and
`QS_POWER_DRYRUN` set (every command becomes `exit 0` or `exit 1`, and the test copy also replaced
the commands with `true`): the card turned into the question, Escape brought the sections back,
Right then Enter confirmed, a failure showed `Shut down failed (exit 1).` with Close focused and
Enter on it brought the sections back, a failed suspend opened the closed Center, and success
showed `Restarting`. Not yet seen on Hyprland, where the focus grab is the real one.

The pill was run on 22/11/2026 the same way, over `power ask` with `QS_POWER_DRYRUN=1` confirmed
in the process's environment first: Shut down out as a pill with its ring; Reboot asked 2.5 s
later took the pill and its own 4 s (the first version kept Shut down's clock and lapsed early,
which this run caught); asked again it ran and the pill read `Failed`; Log out's ring half empty
2 s in; and the row at rest once it ran out. Two hot reloads with the pill out crashed nothing.
The `Shutting down…` face was not rendered: a dry run that succeeds was refused by the session's
own guard, and nothing real was run to see it. No real click was made, so the 400 ms guard was
never exercised by a hand.

## Boot (22/10/2026)

Three cards read from `/run/boot-trust.json` when the panel opens (`bar/BootTrustSection.qml`, the
mapping in `data/BootTrustMath.qml`, tested by `tests/tst_boottrust.qml`). The file is written by a
read-only root oneshot ([boot](../boot-and-storage/boot.md#what-boot-trust-records)), so the shell
needs no privilege. Green needs evidence: Secure Boot on in USER mode, a loader that passes
`sbverify` against our db key, and an enrolled config proven for THIS boot. Anything short of that
is yellow, a failure is red, and no record is Unknown. A boot that does not report its loader
reads `Enrolled` in yellow: the config is there, but nothing proves this boot used it.

Each card explains itself on hover or keyboard focus, through the panel's glass tip, in one
sentence from `BootTrustMath.explain` (22/10/2026): what Secure Boot, the loader and the initrd
are, and why only Limine checks the initrd. The question it answers is "was this boot tampered
with?", so the cards stay readable without the boot notes.

## How it opens and closes

It is the `center` pin in the bar's coordinator
([bar.md](bar.md#contextual-expansion-one-panel-at-a-time-17102026)), so it follows the same rules as
every bar panel, with two differences. It has no window of its own: the island's window draws it
(`bar/IslandDrop.qml`), holds its keys and closes it on a click outside, and the card itself
(`bar/CenterCard.qml`) owns no surface. And since 21/11/2026 a HOVER on the island or the logo opens it
too, without the pin: open that way it shows the same things and takes no keyboard, and it shuts
when the pointer leaves ([island.md](island.md#open)). The rules below are the pin's.

**Its two earlier shapes.** On 21/11/2026 the head moved up to the capsule's row and lost its
title, the status values lost their filled boxes, and the memory readings and the boot's proof
folded behind one `System` row. On 22/11/2026 the head became the logo alone: three switches right
of it and nothing left broke the symmetry about the logo, so each went to a section's own row.
The reformulation of the same day ([above](#the-nixos-center-the-shells-one-panel-behind-the-logo))
made those rows tiles, and the System row a tile with a page.

- **Where:** hung from the logo of the bar that was clicked, as one shape with it: 520 px wide or
  the screen's width less the windows' outer gap on each side, flush under the bar. Measured on
  12/11/2026: 260 px each side of x 1280, the logo's, and 258 each side of 540 on the second
  monitor.
- **One at a time:** opening it closes any other panel, the VPN menu and the media panel (over the
  media panel's IPC, since that one lives outside the coordinator). Clicking the logo of the OTHER
  monitor moves it there; the logical instance is one.
- **Closing:** the logo again, a click outside (a Hyprland focus grab whose whitelist holds the bar,
  so a click on another pill switches panels), or Escape. There is no timeout: the old center closed
  itself after 5 s, which is the wrong behavior for a panel you read and act in.
- **Keyboard:** it takes the keyboard only while open (`OnDemand`), which is what lets Escape reach
  it; Hyprland gives focus back when it closes. Tested with `wtype -k Escape`.
- **A screen that leaves takes it along:** the bars register by screen name, and a bar destroyed by a
  hotplug closes the panel it was holding, so no invisible window is left with the keyboard.
- **From the keyboard:** SUPER alone (22/10/2026), the Windows-key menu, runs `qs ipc call notif
  toggle`, which opens it on the main monitor's logo. The bind fires on RELEASE and only as a
  `click`, so SUPER plus a mouse drag does not open it ([keybinds](keybinds.md#super-alone-opens-the-nixos-center)).

## Driving it from the keyboard (22/10/2026)

Every control in the card carries a `widgets/KeyTarget.qml`: the tiles, a wide one with a switch AND
a page being two stops, the disc and then the rest; the levels, the hardware line, each notification
card and group, the five session actions, and what each page holds.
Escape leaves a page before it closes the panel. One global bind opens the Center; inside it the keys are plain ones:

| Key                        | Does                                                                                                    |
| -------------------------- | ------------------------------------------------------------------------------------------------------- |
| Tab, Shift+Tab, the arrows | walk the controls in reading order; from the panel an arrow starts at the first (Down) or the last (Up) |
| Enter, Space               | what a click does                                                                                       |
| Delete, Backspace          | dismisses the focused notification (a group: all of it)                                                 |
| Escape                     | closes the Center from anywhere; inside a question it only answers no                                   |

**The arrows are linear**, like Tab, not a 2D grid: rows here have 1 to 6 items and change shape
with the history, so "the item below" would be a guess, and a linear walk is predictable.
**The ring shows only for the keyboard**: a click focuses nothing, and every open hands the focus
back to the panel, so the Center never opens with a ring left from last time. Disabled controls
(clear with no history, a target whose monitor is off) are skipped. Not covered: a notification
scrolled out of the list's view is focused without scrolling to it.

Tested on 30/12/2026 in a headless sway, with a virtual keyboard and pointer that stay connected and
stand-ins for every command that acts: Enter on the VPN's disc connected and on the rest opened its
page, Escape left the page and then the panel, Enter on Focus flipped it; the pointer did the same,
the right button on the disc opened the page, and Awake, the color's track and its icon ran their
commands. Bluetooth was not there to try.

Tested on 22/10/2026 with the whole shell in a headless sway: Down lit the do-not-disturb bell,
Up from the panel wrapped to Shut down, Enter asked, Escape answered no, Escape again closed it.
Enter on a power profile was NOT pressed there: it talks to the real power-profiles-daemon.

## Power (18/10/2026)

`bar/PowerSection.qml`, on two pages since 22/11/2026: the profile and what its last apply did on
the Power tile's, the memory and GPU readings on the System tile's, above the boot's proof. The
Power tile wears the profile's icon and is lit while it is not Balanced. The profiles themselves,
what each one changes and why ppd owns them: [power](../hardware/power.md).

- **Three buttons, Balanced, Gaming, Eco.** A click sets `PowerProfiles.profile` through
  Quickshell's native binding (`Quickshell.Services.UPower`), so the shell asks power-profiles-
  daemon over D-Bus and polkit decides; the shell holds no privilege and runs no command. The
  active profile is the one ppd REPORTS, outlined in the accent. A switch ppd did not confirm
  within 3 s turns the status line red (`ppd did not switch`), so a refusal is never silent.
- **A hold says so**: while GameMode holds `performance`, a line reads `Held at Performance by
  GameMode, until it ends`, and the pick underneath stays the one ppd returns to.
- **The status line** is `power-profile-sync`'s last apply, from
  `$XDG_RUNTIME_DIR/power-profile.json`: SignalSift's profile and the llama-swap outcome, red when
  either failed. It is read when the Center opens and 1.5 s after a profile change, never on a
  timer. Without the file the buttons are greyed and the line reads `power-profiles-daemon not
  running`, which is the state before the switch.
- **Five readings**, all from the bar's own 2 s snapshot (no read of their own): available RAM,
  zram's data and the RAM it really takes with the ratio (`/sys/block/zram*/mm_stat`), the NVMe
  swap in use (`/proc/swaps`, any device that is not zram), memory pressure (`full avg10`, yellow
  from 10%, red from 30%, the bar's own alert line), and the GPU BOARD watts from the `xe`
  sensor, captioned `xe sensor, not the wall`. CPU watts are absent on purpose: RAPL is root-only
  here, and a number the shell cannot read is not shown.

The history's height budget grew from 360 to 520 px of reserved space for the new section.

Checked on screen on 18/10/2026 with ppd running: Balanced outlined in the accent, the line
reading `SignalSift balanced · Ollama kept`, and the five cards at 5.4 GB available, 5.1 GB of zram
data in 1.4 GB, 3.0 GB on the NVMe, 0.0% pressure and 45 W on the GPU board with the desktop idle.
The zram card's caption elides its ratio at 520 px; the full text is in its accessible name.

## Battery (29/11/2026)

`bar/BatterySection.qml`, at the head of the Power page on a machine that has a battery, above the
profiles: a laptop's charge and how it is spent are the first thing a power question is about. On
the desk `Battery.present` is false and the page is the profiles alone, with no Nix flag. It only
reads `Battery.qml`, the singleton the bar's pill reads too ([bar.md](bar.md#battery)), so the two
can never disagree.

- **The charge** as a meter, its icon and its colors the pill's: neutral while steady, `colWarn`
  at 20% or less and `colCrit` at 10% or less, and only while it drains. Beside it, what it is
  doing and for how long (`On battery · 2h03 left`, `Charging · full in 30 min`).
- **Four columns**: the rate (drawing or charging, in W), the energy left against the full
  capacity (Wh), the health against the design and the charge cycles. A column UPower has no
  number for reads `n/a` in `colUnknown`, never a 0 that looks like a reading.

The Power tile's tip carries the charge too (`Balanced · battery 50%`), and the bar's pill opens
the Center on this page. The columns are `BatteryMath.readings()`, tested by `tests/tst_battery.qml`.
Read on the t480s on 29/11/2026 through a minimal Quickshell config over the real singleton:
50%, discharging, 11.3 W, 23.2 of 46.5 Wh, health 82%, 252 cycles (`upower -d` agreed).

## Screenshots (18/10/2026)

The Capture tile's page since 22/11/2026 (a section of its own before, always open since v2.3):
three targets, the two monitors by their `my.monitors` names (`ASUS`, `LG`; `Main` and
`Side` on a host that sets none) and Both, and, under them, where the shot goes, the clipboard by
default (as the keybinds do) or a PNG in `~/Pictures/Screenshots`, named
`<date>_<time>_<target>-<connector>.png` (`..._all.png` for the whole layout). A monitor that is not
connected greys its button out.

A click closes the Center and runs `shell-screenshot <target> <copy|save>` (`flameshot.nix`), which
uses grim and `my.monitors`: it waits for the island to go back up, asking the shell how
far it reaches (`qs ipc call bar islandReach`, 0 when shut), then shoots. Until 12/11/2026 it
waited for the Center's own layer, `qs-center`, to leave the frame; the island's layer stays
mapped while shut, so the layer list no longer answers that. Since 20/11/2026 the capture is grim's, not Flameshot's
(10x faster, see [flameshot.md](../apps/flameshot.md#whole-monitors-grim-not-flameshot-20112026)),
the same backend as `sc1`, `sc2` and `scfull`; a notification is the success feedback, and a
failure (a monitor gone, grim failing) is a notification too. No new daemon.

Tested on 18/10/2026: PNGs at native resolution, 2560x1440 (main), 1080x1920 (the LG, rotated) and
3640x1920 (the whole virtual layout); a copy left `image/png` 1080x1920 in the clipboard; and a shot
fired the instant the Center closed showed no trace of it, 909 ms from close to file. Shared images
are often scaled down by the app they are pasted into; the original file is the native one.

## Hardware

**Only when there is something to say, since 30/12/2026.** The main view shows one line, `RAM 91%`
with what is behind it, while a reading is past its limit, and nothing otherwise; a click opens the
System page, whose tile turns amber too. The owner chose it over the line that was always there and
over small graphs. The limits are `data/HwMath.qml`, tested by `tests/tst_hw.qml`:

| Reading  | Speaks at                                       | Goes quiet at             |
| -------- | ----------------------------------------------- | ------------------------- |
| CPU      | 80% of its sensor's ceiling, on a 10 s average  | 3 points under            |
| GPU      | 80% of its sensor's ceiling                     | 3 points under            |
| RAM      | 90%                                             | 3 points under            |
| The disk | 90%, or under 20 GiB free                       | 3 points under, or 23 GiB |

The gap between the two keeps a value on the edge from blinking the line, which would move all that
is under it. They are weighed only while the Center is on screen.

The four readings (`bar/HardwareSection.qml`) head the System page: CPU and GPU temperature, RAM
and disk use, each saying what it is read from in its tip (`coretemp`, `xe`, the bytes used, the
space free). The weather went up to the day's line, which is how the forecast panel opens from
here since the weather left the bar; with no data it is not there. It READS the bar's own snapshot (the `/proc` and
hwmon read every 2 s, and `df` every 30 s): no read of its own. A sensor the machine does not publish
shows `n/a` with `no sensor`, never a number. Colors follow the states catalog
([theme.md](theme.md#states)): a temperature against ITS OWN ceiling (70% warning, 80% degraded, 90%
critical), RAM 90%+ warning, the disk with the same rule as the bar's chip. A card opens its detail
panel, still under the logo: the temperatures for CPU and GPU, CPU and memory for RAM and disk. That
is where the temperature went when it left the bar; the band stays the full view.

Measured on 18/10/2026: CPU 58°C from `coretemp`, GPU 50°C from `xe`, RAM 84%, disk 62% with
361.7 GB free.

## The history, grouped

The list is a VIEW over the server's notifications, never a replacement: grouping removes nothing.
Similar notifications fold into one card (`notifications/NotifGroup.qml`): the app, how many, the
summary, and a tally of what they said (`2 × Capture saved · 1 × Capture aborted`). A click expands it
into its members, each with its own time, text, actions and close; the ✕ on the group closes them all.

**Similar, conservatively:** the same app AND the same summary, each within 5 min of the previous one.
Never grouped: a critical notification, one with actions of its own, a chat message (category
`im.*`). So a run of screenshots folds, while messages keep their sender and their reply buttons.

**Stable delegates.** The model is a list of KEYS (`n:<id>`, or `g:<id>` keyed by the group's OLDEST
member, which a newcomer never changes); a `ScriptModel` diffs strings by value, so an arrival adds
one delegate and a growing group keeps its own, its content read live from a map.

**Times.** The server keeps none, so `Notifs` records each arrival (`arrivedAt`, pruned when one
leaves the history); a card shows `now`, `3 min`, `2 h`. One handed over by a hot reload gets the
reload's time, the closest the shell can know.

Tested on 18/10/2026: three `notify-send -a v23-test Screenshot` with two bodies became one group
reading `3 events` and `2 × Capture saved · 1 × Capture aborted`, while a kitty notification with an
action of its own stayed alone; the three were closed by id afterwards. Expanding a group was not
tried by hand.

## The cards

`notifications/NotifCard.qml`, CONTEXTUAL GLASS: no frame per urgency any more. Hierarchy comes from
type and spacing (the app and the time in small text, the summary bold, the body in `subtext`), the
Center's cards are a faint inset on its glass, and a CRITICAL notification alone gets a 3 px red strip
and a red summary. Normal and low read neutral: urgency is the only semantics freedesktop
guarantees, so a green "success" would be a guess.

## The unseen dot

A 6 px dot on the logo's upper right corner, at a FIXED spot (never moving it), shown only while a notification arrived with the Center closed and has not been seen. Red when
one of those is critical, the accent otherwise. Opening the Center marks them seen; a notification
that is only in the history never lights it, and neither does one carried over a hot reload.

## The toasts

`notifications/Notifications.qml`: only where the island cannot be seen, a fullscreen window over it
or the island off ([island.md](island.md#the-card), 22/11/2026: everywhere else a notification is
the island's). Centered at the top of the main monitor (whichever screen is left when it is
unplugged), 8 px under the bar, 380 px wide, 8 px apart; until 22/11/2026 it stood in the top
right corner. A
toast is the COMPACT card: a 28 px icon, the summary on one line and the body on two, never taller.

- **The icon:** the one the notification brings (its image or app icon), else its sender's
  `.desktop` entry, by the desktop-entry hint or the app name, else the bell. Electron apps send no
  icon at all, so Orca showed only the bell until 07/12/2026.
- **Three at most.** A fourth pushes the oldest off the screen, never out of the history.
- **None while the Center is open**, and opening it clears the ones on screen: the list already shows
  them. Do-not-disturb holds them too. A CRITICAL notification goes through both, as before.
- **Stable cards.** The toast list is a `ScriptModel`, which diffs the array: an arrival creates ONE
  card and the others keep theirs, with their dismiss timers. The old `Repeater` over a reassigned
  array rebuilt every card on each arrival, which restarted every timer (the oddity motion.md
  recorded) and needed a `fresh` flag to tell the newcomer apart. Both are gone.

Tested on 17/10/2026 with `notify-send`: two sent with the Center closed became two toasts and lit
the dot; three more left exactly three toasts (Test 3 to 5); opening the Center listed all five,
newest first, and cleared the dot. The test notifications were closed by id over D-Bus afterwards.

## The service, and what it costs

Quickshell stays the `org.freedesktop.Notifications` server (`Quickshell.Services.Notifications`):
history, actions, icons, images, urgency and DND were all already there, and no other daemon offered
something it lacks. What changed is around it:

- **The history has a cap**, `historyLimit` (100): past it the oldest go, but a CRITICAL or
  RESIDENT notification stays until it is dealt with.
- **The list is virtual.** A `ListView` over a reversed `ScriptModel` instantiates only the cards in
  view, and an arrival adds one delegate instead of rebuilding the list.
- **The icon fallback that could never work was removed.** For a name the current theme lacks, each
  card ran `find` over `/usr/share/icons/breeze*`; NixOS has no `/usr/share`, and no breeze theme is
  installed here, so every such card spawned a process to find nothing. The card now falls back to
  the bell directly (rule 16).
- **Sender data is untrusted.** Icon names, paths, image URLs and bodies come from whoever sent the
  notification; nothing here runs them or passes them to a shell, and the action buttons only call
  the notification's own `invoke()`.
