# 0025. The shell takes Apple's Liquid Glass as a glass profile of its own

The desk's shell (the bar, the glance band, the panels, the toasts, the launcher and the lock's
cards) follows Apple's Liquid Glass guidance. It is a fourth value of `my.theme.glass`, `liquid`,
next to `perceptible`, `clear-gradient` and `solid`, with a tint slider of its own
(`my.theme.liquidTint`). The laptop keeps `clear-gradient`.

- **Status**: accepted; the apps part amended by [0026](0026-liquid-glass-on-the-apps.md)
- **Date**: 17/12/2026

## Context

I wanted the standing monitor's band, and then the whole setup, to look like Apple's Liquid Glass:
clear, light and clean. The shell already had glass through HyprGlass, but in one material, and
every surface looked the same, the bar a strip and the panels slabs. Apple's guidance asks for more
than a blur:

- glass for the navigation layer and not the content;
- no glass on glass;
- color only for meaning;
- concentric shapes;
- controls grouped by function;
- in iOS 27, a slider from Ultra Clear to Fully Tinted.

The options were compared on a canvas of real renders (the "Band do LG: bake-off Liquid Glass"
artifact, 16 and 17/12/2026).

## Options

- **A new profile, `liquid`.** The other profiles stay exactly as they are, and switching back is
  one line in the host.
- **Retune `clear-gradient` into Liquid Glass.** No new option, but the laptop and every earlier
  measurement would change with it.
- **Glass on the band only.** The smallest change, but the band and the bar above it would speak
  two languages.

## Decision

The new profile, across the whole shell, with the apps left as content (nearly opaque, windows
keep their 12 px radius):

- **Two materials.** `clear` (alpha `liquidTint`, 0.3) for what is glanced at, and `read` (at
  least 0.6) for fine print. Panels, menus, the OSD and toasts keep their denser 70% and take only
  the shell's form.
- **One form.** A 24 px radius on every shell surface, a rim light, and padding chosen so the inner
  corners nest.
- **HyprGlass in `contour` mode** on the shell's layers (`liquid-ui`, `liquid-read`), so glass falls
  only where a surface is drawn.
- **The bar as capsules** grouped by function, and the band's charts written in text instead of
  hover-only.
- **Contrast is measured, not assumed.** Secondary text takes the text color on clear glass, after
  the palette's subtext measured 3.9:1 on bright spots.

## Consequences

- The look depends on HyprGlass running. A rebuild that moves Hyprland's own dependencies pauses
  the plugin until the next login, and the clear surfaces then sit on an unblurred desktop, hard to
  read under the launcher ([hyprglass.md](../notes/desktop/hyprglass.md)).
- The lock cannot use HyprGlass (a session-lock surface), so it keeps its own QML glass, aligned to
  the same radius and rim tokens ([lockscreen.md](../notes/desktop/lockscreen.md)).
- More tokens in `Theme.qml`, and a component (`SymbolIcon`) and marks in `Sparkline` that only
  the band uses today.
- What it is and how it is tuned: [theme.md](../notes/desktop/theme.md),
  [bar.md](../notes/desktop/bar.md), [dash.md](../notes/desktop/dash.md).
