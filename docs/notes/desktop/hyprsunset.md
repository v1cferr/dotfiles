# hyprsunset: the blue light curve

`modules/home/desktop/hyprsunset.nix`. Docs: <https://wiki.hypr.land/hypr-ecosystem/user/hyprsunset/>

It acts through the compositor's CTM (`hyprland-ctm-control-v1`), so it does NOT show up in a
screenshot or a recording, which matters because Flameshot is used directly.

**A correction (08/08/2026)**: this used to say the choice was "instead of gammastep/wlsunset
because it is not a shader". The argument was crooked, since gammastep and wlsunset do NOT use a
shader either. What does is hyprshade, and it is against THAT one that the Hyprland wiki recommends
hyprsunset ("preferred to screen shaders as it will not be captured via recording/screenshots").
The real reason to prefer it over the other two is being native to Hyprland's protocol.

## The 13 steps are not excess

Verified in hyprsunset 0.3.3's code: ZERO occurrences of transition/interpolate/gradual, and the
"Graduated transition" issue is still OPEN. It jumps hard at each step's time, and 0.4.0 still does
(its source, read on 30/12/2026).

A small, frequent step is the ONLY way to get a smooth curve out of a tool that only knows how to
jump. If it ever interpolates, this collapses to 3 steps (see `docs/ideas.md`).

## How it runs

`services.hyprsunset` brings up a `systemd --user` SERVICE that only APPLIES a color. The curve is
`my.nightLight.curve` and the one that walks it is `night-light`, a script of this module, on a
timer with one `OnCalendar` per step. The service runs it too, right after it starts.

| Command                  | What it does                                                  |
| ------------------------ | ------------------------------------------------------------- |
| `night-light sync`       | applies what should be on screen now (the timer, a start)     |
| `night-light set <K>`    | holds a color, 2000 to 6500, until 6:00; 6500 is no filter    |
| `night-light toggle`     | no filter, and back to the curve; by day, on is 3800K         |
| `night-light auto`       | lets the hand's color go and returns to the curve             |

**hyprsunset has no profiles since 30/12/2026.** Its own schedule overwrites the temperature, the
gamma AND the identity at every profile (`CHyprsunset::schedule`, 0.4.0), so a color set by hand at
18:40 was gone at 19:00, and so was the brightness set with SUPER+Vol, while the Center's slider
went on showing it. Setting the color again after each profile was rejected: the screen would flash
to the curve's color and back at every step of the evening.

**A color set by hand lasts one night.** The owner chose "until 6:00" over "until the next step"
(what hyprsunset did) and over shifting the whole curve by the same amount. The night's name is the
date six hours ago, kept in `$XDG_RUNTIME_DIR/night-light/`: when it changes, the held color goes and
the gamma returns to 100. No filter set while the curve is neutral holds nothing, or turning the
light on and off at noon would cancel the evening.

Walked on 30/12/2026 with a stubbed clock and `hyprctl`: 4500K set at 18:40 held through 19:00,
00:30 and 05:59, and 06:00 let it go with the gamma.

Kelvin reference: 6500 = a neutral day, 4000 = night, 3000 = late night, 2000 = the small hours.

`max-gamma = 150` gives slack above the default 100 for tuning through IPC, which is what
`brightness-osd` uses as its ceiling (see [`hypr.md`](hypr.md)).

## The night is aggressive on purpose

**06/08/2026**, a rewrite of the schedule inherited from Arch: I work all day on ANOTHER PC with no
filter, so by the time I get here at 18h my eyes are already beaten and there is no treating 18h as
"the start of a mild evening". The old schedule only came down 500K at a time and reached 5500K at
18h, close to neutral, which means real relief only at 22h, 4 h after arriving.

**A second descent, 13/08/2026**: the 06/08 one still felt weak, and this takes another ~200-400K
off each step after 18h. The biggest step is still the 18h one (5000 to 3800) and by 19h it is
already at 3200K, where the previous curve only arrived at 20h.

### The color axis was chosen, and it contradicts `docs/ideas.md`

That file records the priority as reducing BRIGHTNESS before color temperature. Going with color
was deliberate: the automatic dim through gamma existed once and was REVERTED on 08/08 along with
DDC, and bringing it back at 18h is a bigger change than lowering Kelvin.

If this curve is not enough, the NEXT step is progressive gamma from 18h onward, NOT continuing to
drop Kelvin, which from here down only ruins the color with no proportional relief.

### The curve crosses ~3200K on purpose

Below that the color is visibly orange and RUINS a movie, a game or a photo, and from 19h onward
that is the NORMAL state, not the exception.

So SUPER+SHIFT+F9 (`night-light set 6500`, the filter OFF) stops being a rare resource and
becomes the usual gesture when opening media at night; F9 alone picks the curve back up, and 6:00
does it on its own. If it gets in the way too much, the adjustment is raising ONLY the 18h/18:30
step, not flattening the whole curve.

## The gamma story, and how it ended

`gamma` is PERCEIVED brightness (1.0 = normal, below 1 darkens). Between 08/08/2026 and 20/09/2026
it was the only automatic dimming that reached BOTH screens, and the profiles carried it down to
0.8 in the small hours.

**The attempt it replaced**: the UltraGear accepts DDC/CI and got a real backlight curve, much
better than gamma, which darkens the SIGNAL with the backlight wide open. What killed it was the
OTHER screen of the time, a TV on HDMI that does not speak DDC/CI, is not on the network (no
webOS), and CEC does not cover brightness. One screen at 32% next to another at 100% forces the
pupil to readapt on every glance, which tires more than the gain on the good screen, so the
decision was **worse dimming on both over perfect dimming on one**.

**That blocker left with the TV, and both panels that replaced the pair answer DDC.** Since
20/09/2026 the dimming is the real lamp, in [`backlight.md`](backlight.md), and the curve
carries COLOR ONLY: every `gamma` line is gone from it. The two quantities were never the same
thing, and one number was standing in for both only because the hardware could not be reached.

`max-gamma = 150` stays, because gamma is still the MANUAL override: SUPER+Vol moves it instantly,
which a command to each panel, 160 ms, is no match for while a key repeats. The measurement that motivated all of it (the
monitor was at 100% at 20h) is in `docs/history/2026/`.

So auto-dim runs ONLY at night: the day and early evening stay at full brightness, since I may be
working; from 22h onward it darkens down to 0.8 (the floor) and comes back in the morning.
