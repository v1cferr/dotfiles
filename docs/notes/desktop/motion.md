# Motion: Smooth and Subtle

How the desktop moves, across Hyprland (`modules/home/desktop/hypr/lua/appearance.lua`) and
Quickshell (`modules/home/desktop/quickshell/Theme.qml` plus its consumers). One motion language for
both, written down here so the two halves cannot drift apart.

## The aim

Calm while I am concentrating, responsive when I touch something. The reference is the restraint of
macOS plus the easing of [motion.dev](https://motion.dev/), used as a DESIGN reference and never as a
dependency. In practice that means:

- **Fast in, faster out.** An entrance is short and decelerates; an exit is shorter still, because
  nobody waits to watch a thing leave.
- **No visible overshoot.** No bounce, no rubber band, no zoom that draws the eye. One exception,
  asked for: [the island](#the-island).
- **Springs for space, curves for everything else.** Something that MOVES (a window settling on the
  tape, a workspace sliding) gets a near-critically damped spring, which keeps its velocity when it
  is retargeted mid-flight. Opacity and color get a short ease-out.
- **Never on a refresh.** An entrance plays once, when a thing appears; data that updates (a clock,
  CPU, RAM, the weather) changes in place.
- **No decoration that never stops**, except a status that IS motion (an activity badge, a failing
  service), which is information and stays on in every profile.

## The switch: `my.theme.motion`

`my.theme.motion` (`palette.nix`) is `"subtle"` (the default, everything below) or `"off"`. It
lives in `my.theme` because motion is theming that is not color, and it rides the two files the
hot-reload consumers already read (`~/.config/theme/hypr-colors.lua` and
`quickshell-colors.json`), so it is ONE value with two readers (rule 11), never a second option.

There is deliberately no third, "expressive" profile: the brief was subtle, and a profile nobody
uses is dead config (rule 16).

## Hyprland

Three curves, and every leaf names one of them:

| Curve          | Definition                                  | Used for                                                                                   |
| -------------- | ------------------------------------------- | ------------------------------------------------------------------------------------------ |
| `settle`       | spring, mass 1, stiffness 700, dampening 49 | what MOVES: `windows` (and `windowsMove` through it), `workspaces`                         |
| `easeOutQuint` | bezier (0.23, 1), (0.32, 1)                 | entrances: `windowsIn`, `border`, `layers`, `fadeLayersIn`, `specialWorkspace`             |
| `almostLinear` | bezier (0.5, 0.5), (0.75, 1)                | opacity and exits: `fade`, `fadeIn`, `fadeOut`, `windowsOut`, `layersOut`, `fadeLayersOut` |

| Leaf                                | Before (until 17/10/2026)          | Now                                                                |
| ----------------------------------- | ---------------------------------- | ------------------------------------------------------------------ |
| `windows` / `windowsMove`           | 479 ms easeOutQuint                | `settle` spring (~310 ms to rest)                                  |
| `windowsIn`                         | 410 ms, `popin 87%`                | 220 ms easeOutQuint, `popin 97%`                                   |
| `windowsOut`                        | 149 ms linear, `popin 87%`         | 130 ms almostLinear, `popin 97%`                                   |
| `fade` (focus, dim, shadow, popups) | 303 ms `quick`                     | 200 ms almostLinear                                                |
| `fadeIn` / `fadeOut`                | 173 / 146 ms                       | 180 / 120 ms                                                       |
| `border`                            | 539 ms                             | 200 ms easeOutQuint                                                |
| `layers` (in) / `layersOut`         | 400 / 150 ms, `fade`               | 160 / 100 ms, `fade`                                               |
| `fadeLayersIn` / `fadeLayersOut`    | 179 / 139 ms almostLinear          | 150 ms easeOutQuint / 100 ms almostLinear                          |
| `workspaces`                        | 121 to 194 ms almostLinear, `fade` | `settle` spring, `slidefade 8%`                                    |
| `specialWorkspace`                  | (inherited `fade`)                 | 180 ms easeOutQuint, `fade`, pinned so the slide does not reach it |

**Why a spring only for space.** A Hyprland spring IGNORES `speed`: its duration comes out of the
physics (`hyprutils/src/animation/Spring.cpp`), and a retarget keeps the velocity it had. That is
exactly what the scrolling tape wants, where SUPER+scroll can fire a second column jump before the
first one landed: a bezier restarts at zero velocity and stutters, the spring bends. For an opacity there
is nothing to retarget, so a plain curve with a known duration is the honest choice.

**Why these spring numbers.** The damping ratio is `c / (2 * sqrt(k * m))`; 49 / (2 * sqrt(700))
is 0.93, just under critical. Integrated with the same model hyprutils uses (180 Hz steps, its
0.001 value and velocity epsilons), REASONED and not measured on screen, on 17/10/2026:

| Spring                               | zeta     | 90%        | 99%        | at rest    | overshoot |
| ------------------------------------ | -------- | ---------- | ---------- | ---------- | --------- |
| upstream example `easy` (238 / 24.2) | 0.78     | 194 ms     | 450 ms     | 650 ms     | 1.85%     |
| critical (500 / 44.7)                | 1.00     | 178 ms     | 333 ms     | 567 ms     | 0         |
| **`settle` (700 / 49)**              | **0.93** | **133 ms** | **206 ms** | **306 ms** | **0.06%** |

Exactly critical looks right on paper and wrong on a compositor: its tail is exponential, so the
window is visibly "still arriving" for half a second and Hyprland keeps drawing frames until the
epsilon is met. A touch under critical reaches rest in half the time, and 0.06% of a 2560 px
workspace slide is 1.5 px, below what the eye resolves at that speed. The upstream example spring
at 0.78 overshoots almost 2%, which on a window edge IS the rubber band the brief rules out.

**The `dampening` trap.** The wiki and Hyprland's main branch spell the field `damping`, but the
pinned 0.56.2 reads only `dampening` and rejects a spring without it. Main renamed it on
29/08/2026 (#15993) and still falls back to `dampening`, so the old spelling is the one that works
on both sides of the next bump.

**The popin is 97%, not 87%.** Hyprland's popin scales from the center, and on a 2560 px column
87% means the edges travel 166 px each, a zoom you notice. 97% is 38 px: the window settles into
place instead of arriving from somewhere.

**Workspaces slide 8%.** `slidefade 8%` moves the outgoing and incoming workspace 8% of the
monitor's width (205 px on the primary) while they cross-fade, enough to say which way you went
and nowhere near a full-screen slide, which on an infinite tape would compete with the tape's own
horizontal motion. The direction follows the workspace id. With a touchpad (the t480s) it is
`slidefadevert 8%`, to go the way the fingers do: [touchpad.md](touchpad.md#gestures).

**Measured, 17/10/2026, on the ASUS at 180 Hz** (scratch scripts, `/proc/<pid>/stat` utime plus
stime over the run, old block restored from git for the comparison):

| Test                                                         | Old curves              | New curves    |
| ------------------------------------------------------------ | ----------------------- | ------------- |
| 30 workspace switches 120 ms apart (3 runs)                  | 13.4 to 13.7% of a core | 13.4 to 14.1% |
| 6 kitty open and close cycles on an empty workspace (2 runs) | 7.2 to 7.6%             | 6.8 to 7.2%   |

The same within noise: the spring's longer settle tail is not a cost. Every run ended on the
workspace it started on with no window left behind. What these numbers cannot say is how it LOOKS;
there is no frame-pacing tool in the repo, and no dropped-frame count was taken.

### What is left alone

- **Flameshot's overlay** keeps `no_anim` (`rules.lua`): a frozen screenshot must not zoom in.
- **Games and Picture-in-Picture** have no animation rule of their own and none was added. A
  fullscreen toggle runs through `windowsMove`, so it now settles on the spring instead of a
  479 ms bezier. `render_unfocused` and `render_unfocused_fps` are untouched.
- **The lock screen** is a session lock, not a layer, and no animation leaf touches it.
- **No `borderangle` loop**: the wiki's own warning applies (it renders every frame forever).
- **`zoomFactor` and `monitorAdded`** keep the `global` default; nothing here uses them.

### Off in Hyprland

With `my.theme.motion = "off"` the module sets `animations.enabled = false`, the one switch
Hyprland has for all of it. Every leaf stays declared, so going back is the same option.

## Vicinae

Until 17/10/2026 the launcher's layer carried `no_anim`, so SUPER+Q felt instant. It now carries
`animation = "fade"`: no movement at all, 150 ms of easeOutQuint opacity in (`fadeLayersIn`) and
100 ms out (`fadeLayersOut`). The style is pinned on the rule, not inherited, so a later change to
`layers` can never make the launcher zoom.

**The layer is `vicinae-zone` since 0.31.1** (upstream, 11/12/2026): a zone the size of the screen
with the panel inside, so the launcher can be dragged. The rule named `vicinae` matched nothing
until 28/12/2026. The measurements below predate the rename.

**Does the compositor even see the toggle?** Yes. `vicinae open` creates a layer surface named
`vicinae` and `vicinae close` destroys it (`hyprctl layers` goes from nothing to one 1024x644 surface
and back), so every toggle is a map and an unmap, and layer rules apply to it. Vicinae itself has
no animation setting (`vicinae config default` has none), so this rule is the only lever.

**Does the fade cost input latency?** No, by construction and by measurement. In 0.56.2
`CLayerSurface::onMap()` hands keyboard focus to the layer BEFORE it applies the entrance
animation, so the first keystroke reaches the search field on the first frame, whatever the
opacity is. Measured on 17/10/2026, `vicinae open` to the layer listed by Hyprland, 8 opens each:

| Rule                 | exec to mapped |
| -------------------- | -------------- |
| `no_anim` (before)   | 12 to 14 ms    |
| `animation = "fade"` | 12 to 14 ms    |

The fade starts on top of that, and easeOutQuint puts it past half opacity within roughly the
first 20 ms, so the launcher reads as present on the same frame it would have before.

**Rapid toggling.** 20 `vicinae toggle` calls back to back, then a check: the number of `vicinae`
layers matched Vicinae's own `vicinae state open` every time, under both rules, and none was left
behind after a close. A surface that unmaps mid-fade is drawn out of its last frame by Hyprland and
is gone 100 ms later; it never takes input. One thing this test showed that is NOT ours: under
that spam Vicinae's own IPC drops some toggles, so 20 toggles do not always end closed. It happened
with `no_anim` too.

**If it ever feels slower**, the revert is the one line in `rules.lua` back to `no_anim = true`;
an instant launcher beats an animated one, and that was the condition this was accepted under.

## Quickshell

Durations live in `Theme.qml` as tokens, one per MEANING, and a consumer never holds a literal:

| Token          | Value  | Meaning                          | Used by                                                   |
| -------------- | ------ | -------------------------------- | --------------------------------------------------------- |
| `motionFast`   | 90 ms  | a direct answer to a key         | the OSD's volume and brightness bars                      |
| `motionHover`  | 120 ms | a hover's color or border        | pills, workspace buttons, menu rows, notification buttons |
| `motionNormal` | 180 ms | something appearing or moving    | popovers, the workspace indicator, a toast, page dots     |
| `motionSlow`   | 300 ms | a value settling                 | meters, the media progress bar, the CPU cores             |
| `ms(d)`        | `d`    | a one-off that still obeys `off` | the glance band's own choreography (below)                |

`Theme.hoverIntent` (200 ms) sits next to them and is NOT a motion token: it is how long the pointer
rests on a bar pill before its panel opens ([bar.md](bar.md#contextual-expansion-one-panel-at-a-time-17102026)),
a threshold for intent rather than an animation, so `off` leaves it alone. The 300 ms close slack
of the panels is the same kind of number.

All of them are `NumberAnimation`/`ColorAnimation` with an ease-out, deliberately. Qt's
`SpringAnimation` was weighed for the moving parts and rejected: it is tuned by `spring`/`damping`
values with no duration, which is the opposite of what a token needs, and nothing in the shell is
retargeted fast enough for velocity to matter. A Behavior already restarts from where the value IS.
The island is the one place that uses it (below).

**The glance band keeps its own numbers** (the 320/560 ms entrance, 420 ms page slides, the
520 ms services rail, the 1100 ms weather draw-in), wrapped in `Theme.ms()`: they were chosen as
one choreography on 07/10/2026 ([dash.md](dash.md#motion)), they play when a page turns on its
own and not when I act, and folding them into the shell's tokens would retune a design that works.

### The island

The capsule around the logo ([island.md](island.md#how-it-moves)) is the ONE surface that moves on
a spring and overshoots, since 12/11/2026. The owner asked for it by name, "modern animations like
motion.dev", and chose the slight overshoot over a damped spring knowing it breaks the rule above.
It stays an exception because of what the island is: small, in the middle of the bar, and moving
only when something happened, so a little life there reads as an answer and not as decoration. A
window, a panel or the bar's own items still obey the rule.

The two numbers are tokens (`Theme.islandSpring`, `Theme.islandDamping`), picked by measuring and
not by eye: a 3.9% overshoot, at rest within 320 to 353 ms. Closing is not a spring: it eases out
over `motionHover`, so "fast in, faster out" holds there too. `my.theme.motion = "off"` removes all
of it.

The island opening downward on a hover ([island.md](island.md#open)) is the same exception and the
same two tokens: its body comes down on the spring (3.6% past its height, at rest in 352 ms) and
goes back up on the short ease. Since 21/11/2026 what opens is the NixOS Center itself, as one shape:
its width springs from the capsule's to 520 px, and its height, a long way down, is damped harder
(0.45), so it settles in under 390 ms with no bounce.

What the island holds has no clock of its own (22/11/2026, after a live recording showed the
glass coming down bare and the content snapping): its opacity follows how far the glass has come,
a card turning into the Center cross-fades on that same progress, and once the Center has settled
a change of its own size is a `motionNormal` ease, never the spring, with what enters fading in on
the same ease (`widgets/FadeIn.qml`). The rule it keeps is the one the owner put as "fluid and
harmonious": the content and its glass arrive together.

The wave beside the cover ([island.md](island.md#the-wave)) never stops while music plays, and is
not decoration: it is the spectrum of what is heard, a status that IS motion. Unlike the other such
statuses it does go with `my.theme.motion = "off"`, since the cover and the title already say that
something plays.

### Off in Quickshell

`my.theme.motion = "off"` reaches `Theme.motionReduced`, and every token and `ms()` returns 0, so
each Behavior jumps straight to its value. The decorative motion (`WeatherAmbient`'s sun and rain,
which since 17/10/2026 plays for 8 s and holds still in any profile) does not play at all. What does NOT stop is a pulse that is a status: a running CI
job, a failing service, a tile past its limit, an INMET alert. Those carry information, and
removing their motion would remove the signal. The workspace marks stopped pulsing on 18/10/2026:
a steady dot says "a window opened there" as well, and a loop that never ends is not a signal.

Tested on 17/10/2026 by a probe in `shell.qml` against the live shell: `subtle` resolved to
90/120/180/300 and `off` to 0 everywhere, with no QML error on either reload (the probe and the
forced fallback were reverted).

### Popovers

A popover is two motions from two owners, on purpose. Hyprland fades the LAYER (`fadeLayersIn`,
150 ms; out in 100 ms), and `widgets/PopIn.qml` drops the CARD 6 px out of the bar in 180 ms
(`motionNormal`, OutCubic) on a `Translate`. The compositor cannot do the second part: a layer's
`slide` always travels from the monitor's edge, and its `popin` scales from the center, which reads
as a zoom instead of a drop.

- **Once per show.** `PopIn` restarts when `shown` turns true and never otherwise, so a popover whose
  content changes while it is open (the hint following the pointer from pill to pill, a meter
  updating) does not move. `PopCard` takes `shown` from each popover's window, bound explicitly: the
  attached `QsWindow.window` was still null when the card completed (logged on 17/10/2026), so it is
  not trusted to carry the visibility.
- **Nothing waits for it.** It is a transform, so the card is laid out, hoverable and clickable from
  the first frame; the translate only moves where it is painted for 180 ms.
- **The top 6 px are clipped while it drops**, since the window is exactly the card's size. That is
  the look: the card comes out from under the 4 px gap below the bar, and the layer is still fading
  in while it happens.
- **Who has it**: the eight `PopCard` popovers (calendar, weather, usage, temps, net, VPN stats, the
  hint, the glance band's tips), plus the VPN panel, the power menu and the media panel. `TrayMenu`
  does NOT: a context menu should be there when the click lands, so it gets the layer fade only.

Tested on 17/10/2026 through `qs ipc call mpris toggle` with a temporary log in `PopIn`: one 180 ms
run per show, none on hide, ending at y = 0.

### The workspace indicator

`bar/WorkspaceStrip.qml` since the floating clusters (17/10/2026), unchanged in behavior. Until
17/10/2026 every workspace button painted its own "active" fill, so a switch was two
cross-fades in two places. Now the active state is ONE rounded highlight, under the buttons, that eases to the
active button's `x` and `width` in 180 ms (`motionNormal`, OutCubic); the active button turns
see-through and its glyph's color follows over the same 180 ms, so it is never dark on dark while
the pill is on its way. A Behavior restarts from where the pill IS, so hammering SUPER+1..4 moves
it toward the latest target instead of queuing slides.

The first placement does not slide (`placed` flips one event loop after the pill first appears,
otherwise it would fly in from x = 0 at startup), and when the active workspace is not one of this
bar's buttons (a workspace from the other monitor) the pill simply hides, which is what no button
being active looked like before. No size in the bar changes: the strip is exactly its row of
buttons. Traced on 17/10/2026 with a temporary log while switching
1, 3, 2: the pill's target followed each switch, and the first frame did not slide.

### Notifications

The FIRST toast is a new layer, and Hyprland's layer fade is its entrance. A toast that JOINS others
on screen used to appear in place with nothing at all; it now settles 8 px down into its slot while
it fades in (180 ms, `motionNormal`, OutCubic). Leaving is the compositor's 100 ms layer fade for
the last toast, and an instant removal for one among several, which keeps the column from
shuffling while you read it.

**Stable cards, so "animate on create" is enough** (since 17/10/2026). The toasts are a
`ScriptModel`, which diffs the array: an arrival creates ONE card and every other card stays the
object it was, so the entrance simply plays in `Component.onCompleted` when the new card is not the
only one. Before, the toast list was a plain array reassigned on every change, the Repeater rebuilt
every card, and a `Notifs.fresh` flag had to name the newcomer; it also restarted every toast's
dismiss timer on each arrival. Both are gone ([nixos-center.md](nixos-center.md#the-toasts)).

The NixOS Center enters like every bar panel: the layer fades in (Hyprland) while the card drops
6 px out of the bar (`PopIn`, 180 ms). It has no exit animation of its own beyond the layer fade.

### Data holds still

Two places animated because a VALUE changed, not because I did anything, and both stopped on
17/10/2026 ([dash.md](dash.md#motion) has the detail):

- **The glance band's tiles** rolled their digits for 650 ms on every reading. The digits now change
  in place; the bar under them still eases over `motionSlow`, so a change is still visible, as a
  shape.
- **The 24-hour weather chart** replayed its 1.1 s draw-in on every feed refresh. It now draws in
  on the first data and when its page comes around, and a refresh repaints in place.

What still eases on a value, deliberately: meters and progress bars (`motionSlow`, a bar sliding
300 ms is a shape changing, not text moving) and the OSD (`motionFast`, 90 ms, so a held volume key
never lags its bar). Clocks and every text reading change in place.

## Measured cost, and what was not measured

Idle, 30 s windows of `/proc/<pid>/stat` on 17/10/2026, the session at rest on its usual windows:

|            | Before          | After         |
| ---------- | --------------- | ------------- |
| Quickshell | 18.6% of a core | 17.4 to 18.3% |
| Hyprland   | 9.1%            | 8.4 to 8.6%   |

No change, and no new process: everything here is configuration of the compositor and the shell
that were already running. (The RSS figures moved with the many hot reloads of the test session and
say nothing about this change.)

**A correction worth keeping (17/10/2026, the same day).** This section used to conclude that the
idle Quickshell figure was "NOT animation" but the bar's polling, because stopping the weather
ambient left it at 14.4%. That was WRONG, and the reason is instructive: the cost WAS an animation,
an invisible one. The INMET alert chip's pulse was gated on `parent.visible`, and inside an
animation `parent` is not the chip but its always-visible row, so the pulse ran with no alert on
screen and kept the band drawing every frame. Stopping the ambient could not show it, since the pulse
alone was enough to keep the frames coming.

### The Adaptive Glass redesign, measured (17/10/2026)

Two methods, because the live session cannot run two configs side by side without doubling the bars:

**A/B in a headless sway** (software rendering, a 2560x1440 and a 1080x1920 output, each tree
started fresh, 25 s to settle, then 20 s windows of `/proc/<pid>/stat`). Software rendering makes
every repainted pixel cost CPU, so it exaggerates repaints; it is the right tool for comparing them.

| Tree                                     | Quickshell                            |
| ---------------------------------------- | ------------------------------------- |
| before the redesign (57af8649)           | 57 to 66% of a core                   |
| the redesign, before the two fixes below | 71 to 81%                             |
| the new bar on the old band              | 57 to 66% (the bar costs nothing)     |
| the old Repeater sparkline put back      | 76 to 85% (the canvas one is cheaper) |
| the alert pulse stopped                  | 17%                                   |
| final, rain forced, the ambient looping  | 72 to 83%                             |
| final, rain forced, the ambient settling | 16%                                   |
| **final**                                | **16%**                               |

RSS was 495 to 508 MB in every run, old and new alike (software buffers dominate it there).

**Live, on this machine** (GPU rendering, the usual 30 s windows, the session at rest; the "before"
was the 2 h old process, the "after" a fresh one with the fixes hot-reloaded):

|                                   | Before                          | After               |
| --------------------------------- | ------------------------------- | ------------------- |
| Quickshell                        | 18.7 to 20.2% of a core, 152 MB | 5.8 to 7.2%, 161 MB |
| Hyprland, with the new layer blur | about 18%                       | 15.8 to 17.8%       |

The blur on the shell's layers did not show up in Hyprland's CPU; GPU time was not measured.

### The Powerline and the NixOS Center, measured (17/10/2026, v2)

Same two methods. **Headless A/B** of the tree before v2 (`d39efa32`) against v2, each started fresh
twice, three 20 s windows per run, software rendering:

| Tree      | Quickshell CPU          | RSS           |
| --------- | ----------------------- | ------------- |
| before v2 | 16.2 to 16.9% of a core | 453 to 492 MB |
| v2        | 15.9 to 16.8%           | 500 to 510 MB |

The same CPU, and 20 to 45 MB more resident under software rendering, where every window buffer is
in the process; not attributed further.

**Live, on this machine** (the session at rest, 30 s windows; the "before" an hours-old process,
the "after" a fresh one after `qs-restart` and 40 s to settle):

|                            | Before v2             | After v2     |
| -------------------------- | --------------------- | ------------ |
| Quickshell CPU             | 5.9 to 6.4% of a core | 4.9 to 5.7%  |
| Quickshell child processes | 1                     | 1            |
| Quickshell RSS / PSS       | 124 / 97 MB           | 273 / 243 MB |

The memory row is NOT a regression measured: a freshly started Quickshell sits near 270 MB and comes
down over time (a fresh instance the same day read 276 MB and 112 MB an hour later), so a fresh
process against an old one says nothing; the A/B above is the comparison. Hyprland's own CPU swung
from 6 to 14% with what was on screen in both, so it is not claimed either way.

**Interactions:**

| Scenario                        | Method                                                                         | Result                                                                         |
| ------------------------------- | ------------------------------------------------------------------------------ | ------------------------------------------------------------------------------ |
| open and close the NixOS Center | 20 cycles over IPC in the headless harness                                     | about 5 cs of CPU (50 ms, software rendering) per cycle above idle             |
| a burst of notifications        | 110 `notify-send` in 399 ms with DND on, live                                  | 170 ms of Quickshell CPU, RSS unchanged, the history cap closing the oldest 11 |
| a monitor plugged and unplugged | a headless output added and removed, live, the Center open on the main monitor | a bar created and destroyed with it, the Center untouched, nothing logged      |

**Not measured, and not claimed:** GPU time and frame pacing (no tool in the repo), a fullscreen
game at 180 Hz with the shell running, overlapping translucent windows under HyprGlass (it is off,
[hyprglass.md](hyprglass.md)), and a NixOS Center open on a monitor that is then unplugged (the test
could not open it there; the code closes a panel whose bar is destroyed).

Not measured, and not claimed: frame pacing and dropped frames (there is no tool for it in the repo,
and Hyprland's debug overlay was not used), GPU load, and how any of this LOOKS. The curves and
durations above were chosen from the numbers and checked for errors live; the visual judgment is
mine to make at the desk, and every value is one line to tune.

## Rejected

- **A spring everywhere.** An opacity has nothing to retarget, and a spring's duration is not
  something a token can name.
- **Exactly critical damping** for `settle`: the exponential tail keeps the compositor animating
  for ~570 ms to move a window 99% of the way in 333 ms.
- **The upstream example spring** (`easy`, zeta 0.78): a 1.85% overshoot is a visible bounce on a
  window edge.
- **Hyprland's `slide` for popovers and the launcher**: it always travels from the monitor's edge.
- **`popin` for Vicinae**: the brief allowed minimal or no scale; none is the safer of the two.
- **Plugins** (hyprfocus, hyprtrails) and any animation library: nothing here needed one.
- **An "expressive" profile**: nobody asked for it, and it would be dead config.

## Applying

Hyprland's Lua and Quickshell's QML are hot-reloaded from the repo, so the curves, the tokens and
every QML change were already live when they were committed. `my.theme.motion` lives in the
generated files, which change only with a `rebuild`; until then both consumers fall back to
`subtle`. Nothing here needs a new session.
