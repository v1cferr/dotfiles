# 0026. Under the liquid profile the apps are glass too, the whole window

Under `my.theme.glass = "liquid"`, every app that can paint its own background does so at a
declared alpha (`my.theme.appAlpha`), across the whole window, and HyprGlass blurs what shows
through. Games and true fullscreen stay out, as before. This amends
[0025](0025-liquid-glass-shell-profile.md), which left the apps as content.

- **Status**: accepted
- **Date**: 18/12/2026

## Context

With the shell in Liquid Glass, I wanted the same material on the apps: kitty, Zen, Zed, the GTK
and Qt apps. HyprGlass already glassed every window that was not opaque, but every app painted a
solid background, so nothing showed through.

Apple's guidance is the opposite of what I wanted. Liquid Glass belongs to the navigation layer,
the bars and the sidebars, and not to the content, because long text over glass loses legibility.
iOS 26.1 even added a Tinted option after complaints about exactly that.

The options were compared on the same canvas as 0025, board "Apps · vidro na janela inteira",
over three frames of the real wallpapers. The worst one, a bright Pandaria valley, was the test.

## Options

- **Glass on the frame only**, Apple's way: sidebars, tab strips, toolbars and the terminal; the
  page, the code and the file list stay solid. The safest for reading.
- **The whole window.** The app's whole background translucent, text included in front of it.
- **The terminal only.** The smallest change.

For the apps that cannot paint a translucent background (Electron and Chromium: Orca, Chrome,
Obsidian), two options: opaque, keeping the window's own border, or the whole window at 0.88 through
Hyprland's opacity, which dims the text along with the background.

## Decision

The whole window, on every app, at the alphas the bake-off settled. Electron and every other app
that cannot paint its own background take the window at 0.88 (the "fade" option), so literally
every window is glass; video, games and fullscreen stay out.

| Family   | Alpha | How the app paints it                                                      |
| -------- | ----- | -------------------------------------------------------------------------- |
| terminal | 0.70  | kitty's `background_opacity`                                               |
| browser  | 0.75  | Zen's background variables in `userChrome.css`, and its Linux transparency |
| editor   | 0.75  | Zed's `theme_overrides`, with `background.appearance = "transparent"`      |
| gtk      | 0.75  | the window's background in the extra CSS that GTK 3 and GTK 4 load         |
| qt       | 0.80  | Kvantum's `translucent_windows`, with the window element at that alpha     |
| other    | 0.88  | Hyprland's window opacity, text included; 1.0 in fullscreen                |

The global 0.98 window opacity goes away under liquid. In the five families the text stays at
100% and only the background is translucent; in the rest the text fades to 0.88 with the window.

## Consequences

- Legibility now depends on the wallpaper. Text is measured against the brightest part of the
  frame behind it; a family that falls under 4.5:1 there gets a higher alpha
  ([theme.md](../notes/desktop/theme.md)).
- Web pages stay the sites' own. Zen's `allow_transparent_browser` would make pages with no
  background clear too, and break light sites.
- Electron apps get the weaker glass: their text fades with the window, and Orca's own translucent
  material was not enough (it clears only its terminals).
- An exempt list in `rules.lua` must name every app that paints its own glass, or it is dimmed
  twice.
- Every other profile is unchanged. Switching back to `clear-gradient` or `perceptible` restores
  the opaque apps and the 0.98 rule.
