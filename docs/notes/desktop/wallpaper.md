# Wallpaper: hyprpaper, Skwd-wall, and the pools both draw from

Two backends behind one module, `modules/home/desktop/wallpaper.nix`. hyprpaper is the default on
every host; this desk runs Skwd-wall (`modules/home/desktop/skwd-wall.nix`) for live wallpapers and a
gallery, with hyprpaper kept as its fallback.

## Skwd-wall

Installed from upstream's own flake (`github:liixini/skwd-wall/nix`), pinned in the lock, version
1.0.0-beta.29 (16/12/2026). It is not in nixpkgs, stable or unstable (checked 16/12/2026).

## hyprpaper and the pools

`modules/home/desktop/wallpaper.nix`. hyprpaper (Hyprland's official daemon: static, light, declarative),
drawing a random photo per monitor out of `~/Pictures/wallpapers/`, with the packaged
`nixos-artwork` one as the fallback for an empty pool.

**One pool per ORIENTATION, `wide/` and `tall/`, and that is not tidiness.** hyprpaper covers, so a
16:9 frame on the standing panel keeps 56% of its width and a 9:16 one on the main panel keeps 32%
of its height. Mixing the two pools would mean half the draws landing badly cropped.

**The photos are STATE, not config (rule 6)**, the same call the lock screen's art made: no binary
in git, no URL that can rot the build, and adding one is dropping a file. Restic covers the path.

**DARK is a measurement here, not a taste.** The criterion is ImageMagick's `%[fx:mean]`, the mean
luminance on a 0 to 1 scale, and the bar is roughly 0.15. What shipped measures 0.067 to 0.164
(Milky Way over Chapada dos Veadeiros, Serra da Canastra, Serra Catarinense and others, plus one
Hubble galaxy), while the daylight dune shots that the same search returned came back at 0.30 and
up. `identify -format
"%f|%w|%h|%[fx:mean]\n"` over a folder ranks candidates in one pass, and it is worth rerunning on
anything new that goes in.

**One monitor at a time.** `wallpaper-shuffle` takes `1` for the main panel, `2` for the standing
one and nothing for both, which is the numbering `my.monitors` already uses. The aliases are `wp1`,
`wp2` and `wp`. Anything else prints the usage and exits 2, so a typo does not silently redraw the
wrong screen.

**The boot draws NOTHING when a pin exists.** A pool can hold a `.pinned` symlink; with no
argument (the activation and the unit's `ExecStartPre`) the script honours it, so the same pair
comes back on every boot. `1`, `2` and `both` always draw, and `wallpaper-shuffle pin` (alias
`wppin`) freezes whatever is on screen as the new boot choice. The pin is a DOTFILE on purpose:
the `*` glob that feeds the draw never sees it, so it cannot be drawn as if it were a photo.

**The Hubble set comes from ESA/Hubble, not from images.nasa.gov.** The NASA archive serves most
Hubble frames at 1280 px wide, which a 2560 panel would stretch twice over; the ESA/Hubble CDN
(`cdn.esahubble.org/archives/images/large/potwAASSa.jpg`, CC BY 4.0) has them at full size, and the
Picture of the Week IDs are predictable enough to sweep a year from the 700 px thumbnails first.
The keepers were picked by eye off a contact sheet, since luminance alone let lensing clusters and
near-empty frames through: one galaxy carrying the frame, like the Megamaser that started it.

**Each photo can carry a CAPTION**, drawn by the shell in the bottom-right corner of its screen
(`quickshell/caption/Caption.qml`). The facts live next to the image as `<name>.json` (name of the
object, the ESA title, distance, constellation, credit), and the shuffle copies the chosen photo's
file to `~/.cache/wallpaper/{wide,tall}.json`, which the component watches. A photo with no sidecar
writes an EMPTY caption rather than leaving the previous one on screen.

It is NOT burnt into the image, for three reasons: hyprpaper covers, so a bottom-right corner is
exactly what a crop can cut; the text would change size with every photo's resolution; and the
originals would turn into edited copies. It sits on the BOTTOM layer, over the wallpaper and under
every window, reserves nothing and takes no input, so it is visible exactly when the wallpaper is.
The credit line is not decoration either: the ESA/Hubble frames are CC BY 4.0, which asks for it.

A distance is left blank when the source has none, instead of filled from memory: ESA leaves some
empty, and NGC 5765B (the Megamaser) had no reliable figure in any source checked.

**Every branch in that script is an `if` and never `[ x ] && y`.** `writeShellApplication` turns on
`set -e`, and a failing left side of `&&` takes the whole script down. The empty-pool path lands
exactly there, which is the one case that MUST survive: a pool with nothing in it is supposed to
fall back to the packaged image, not abort and leave the screen bare. Tested with the pool emptied:
it falls back and exits 0.

**The symlink is read at START, the IPC applies it NOW.** The config points at
`~/.cache/wallpaper/{wide,tall}`, which is what hyprpaper reads when it comes up; `wallpaper-shuffle`
repoints those and then calls `hyprctl hyprpaper preload` plus `wallpaper` with the REAL path,
because hyprpaper caches by path and the link's own path never changes. It runs on activation, as a
non-fatal `ExecStartPre` on the unit, and by hand whenever a new photo goes in the folder.

**It no longer matches the lock screen, on purpose.** The old contract was "the same 2 images, so
unlocking changes nothing", and it died when the lock started drawing from its own art folder. The
two surfaces now have different jobs: the lock is where art gets looked at, the desktop is what
sits behind the work, which is why one is picked for the subject and the other for being dark.

**The config format (hyprpaper 0.8.x) is why the screen went BLACK.** 0.8 swapped the flat format
(`wallpaper = MONITOR,path` plus `preload =` plus `ipc =`) for a CATEGORY
(`wallpaper { monitor = …; path = …; }`). `preload` and `ipc` do not even exist in the binary
anymore: `strings hyprpaper | grep -c preload` gives 0.

With the old format hyprpaper COMES UP, finds the monitors, and logs "Monitor DP-2 has no target:
no wp will be created". No layer surface is created and the background stays black, with no parse
error to give away the reason.

home-manager's `services.hyprpaper` module still generates the OLD format, so the config is written
here through `xdg.configFile` and the module comes in only with `enable`, providing the
`systemd --user` service and the package. If the module ever learns the new format, this goes back
into `settings` and the file gets shorter.

**Why `pathOf` reads the directory instead of building the string**: the FILE name inside the
package does NOT follow a pattern. Most are `nix-wallpaper-<attr>.png`, the catppuccin ones are
`nixos-wallpaper-<attr>.png`, and gradient-grey is `NixOS-Gradient-grey.png`. Building the path by
string would break on a swap, and that is exactly what made the "switching = 1 line" comment a lie.
The options are in
`nix eval nixpkgs#nixos-artwork.wallpapers --apply builtins.attrNames`, about 30 of them.
