# Wallpaper: hyprpaper, Skwd-wall, and the pools both draw from

Two backends behind one module, `modules/home/desktop/wallpaper.nix`. hyprpaper is the default on
every host; this desk runs Skwd-wall (`modules/home/desktop/skwd-wall.nix`) for live wallpapers and a
gallery, with hyprpaper kept as its fallback.

## Skwd-wall

Video wallpapers, Wallpaper Engine scenes and a gallery that browses Wallhaven and the Workshop.
Why it and not the alternatives, and the trust it takes: [decision 0024](../../decisions/0024-skwd-wall-for-live-wallpapers.md).

**Where it comes from.** Upstream's own flake (`github:liixini/skwd-wall/nix`), pinned in the lock,
version 1.0.0-beta.29 (16/12/2026); not in nixpkgs, stable or unstable (checked 16/12/2026). Its
nixpkgs follows unstable. The packages are prebuilt tarballs with fetchurl hashes in
`nix/release.json`, so a bump is `nix flake update skwd-wall` plus a look at that file's diff.
The suite is 756 MiB in the store, most of it the SigLIP 2 model behind the semantic search.

**Only the desk has it.** `modules/home/desktop/skwd-wall.nix` is imported by
`hosts/ex-b560m-v5/home.nix`, and setting `my.wallpaper.skwd` is what switches `wallpaper.nix`
over. The laptop's toplevel was byte-identical before and after the install (16/12/2026).
Upstream's NixOS module is not used: it installs the suite and the unit for every user of the
machine and always ships the model.

**The processes.**

| Process                     | Lifetime                                                                     |
| --------------------------- | ---------------------------------------------------------------------------- |
| `skwd-walld`                | The user unit, the only resident piece; bound to `graphical-session.target`  |
| `skwd-paper-v2 serve`       | The renderer, started by the daemon on demand, in the daemon's cgroup        |
| `skwd-wall-vk`, `-still`    | Its workers: one shared Vulkan process for video and scenes, one for stills  |
| `skwd-lens`                 | The semantic search, started on demand by the GUI or for indexing            |
| `skwd-wall-v2`              | The GUI, from Vicinae; it exits when closed                                  |
| `skwd-helm`                 | The CLI over `$XDG_RUNTIME_DIR/skwd-wall-v2/wall.sock`                       |

The renderer gets its own process group but stays in the unit's cgroup, so a stop takes it along:
measured 16/12/2026, `skwd-wall-still` sat in `skwd-walld.service` and none was left after a stop.
A restart restored both screens in 278 ms. Its stderr goes to `/dev/null` upstream, so only the daemon is in the
journal.

**The state** is the GUI's, and a switch never writes over it:

| Path                                  | What                                                          |
| ------------------------------------- | ------------------------------------------------------------- |
| `~/.config/skwd-wall-v2/config.json`  | Every setting; the GUI rewrites it on each change             |
| `~/.local/share/skwd-wall-v2/`        | `wall.sqlite`: favourites, history, playlists                 |
| `~/.cache/skwd-wall-v2/`              | Thumbnails and blocks, rebuilt on demand, outside the backup  |
| `~/Pictures/wallpapers/downloads/`    | What Wallhaven and the Workshop download                      |
| `~/Pictures/wallpapers/animated/`     | Videos dropped in by hand (MoeWalls, DesktopHut, Pexels)      |

A link from the store would break the saves, since the GUI writes beside the file and renames it
(upstream issues #62 and #115). So `skwd-wall-prefs` MERGES before each start, while the daemon is
down: a seed under the file, the file, and the held keys on top. Seeded, then the GUI's: the
download folders, the fullscreen pause and the process pause. Held on every start: the library,
`animated/` alone (16/12/2026, my call: the gallery shows videos only, the photos are
hyprpaper's), `theme.policy = "off"`, `features.matugen = false`, `drawing.enabled = false`.
Wallhaven's stills still land in `downloads/`, outside the gallery. The palette is Stylix's
([decision 0012](../../decisions/0012-stylix-applies-the-palette.md)), and the drawing transition
wants a model that is not installed. The GUI's own colours can still be picked in its settings.

**Under Skwd-wall the draw is a VIDEO** (16/12/2026, my call: live wallpapers only).
`wallpaper-shuffle 1`, `2` and `both` (`wp1`, `wp2`, `wp`, the Vicinae entry, SUPER+CTRL+I) pick a
random clip from any `landscape/` folder under `my.wallpaper.animated` for the main panel and any
`portrait/` one for the standing panel, and send it through `skwd-helm apply --output <connector>`.
The photo pools are hyprpaper's alone, the fallback that cannot play a video; an orientation with
no clip yet falls back to a photo rather than a black panel. The BOOT path and the activation
never draw on Skwd-wall: the GUI's choice is state. `wppin` only matters to hyprpaper.

**The binds.** SUPER+SHIFT+I opens the gallery and a second press closes it (a second
`skwd-wall-v2` closes the running one, tested 16/12/2026); SUPER+CTRL+I is a new draw on both
panels. A pick in the gallery used to land on both panels, a landscape clip on the standing LG
too. Since 20/12/2026 the bind runs `wallpaper-picker`: the gallery opens on the focused monitor,
filtered to its shape (`skwd-helm ui orient wide|tall`, from the panel's Hyprland transform), and
the held `general.applyOnPickerMonitor` (the GUI's "Apply only on the picker monitor") sends the
pick there alone. Tested live: a pick on DP-1 changed DP-1 and left DP-2 as it was. The I family was the wallpaper's on Arch; SUPER+I alone is the tape's `consume`.

**A bare screen on the first start, and the fix.** Skwd-wall restores what it showed last, so on its
very first start it had nothing and both panels went BLACK (16/12/2026), with hyprpaper stopped by
the Conflicts. The unit now runs `wallpaper-shuffle adopt` as its `ExecStartPost`: a connector that
`skwd-helm current` reports EMPTY gets a clip of its orientation (else the photo boot pick), and
one it restored is left alone. The same day showed the draw could pick a JSON: `pick` took every FILE in the pool,
and each photo's `<name>.json` sits beside it, so half the draws were JSON (a black screen under
hyprpaper too, and a renderer that never came up under Skwd-wall). It now takes images only.

**The fallback is one command.** `skwd-walld` declares `Conflicts=hyprpaper.service`, and under
Skwd-wall hyprpaper loses its `WantedBy` but keeps its config and its `ExecStartPre` draw:

```sh
systemctl --user start hyprpaper    # stops skwd-walld and its renderer, draws from the pools
systemctl --user start skwd-walld   # and back
```

For good, drop the import from the host and rebuild; for a bad release, roll the lock back.

**Catalogs.**

- Wallhaven is native and needs no key for SFW browsing; the default filters are already SFW only.
- The Workshop has two backends upstream: the Steam client one needs the proprietary
  `skwd-deck-steamworks` and a running Steam, the steamcmd one a Steam Web API key. Neither is set
  up (16/12/2026). Upstream reads that key only as plain text from `config.json`, so a key would
  come from Bitwarden through sops and be merged in at start, never put in the tree.
- What Steam already downloaded under `steamapps/workshop/content/431960` is found by the library.
- Skwd-wall's own Pexels and Unsplash sources are PHOTOS only and need a key; its YouTube source
  is its only video one and wants `yt-dlp` on its PATH (none of them is set up, 16/12/2026).
- Scene types `web` and `application` are refused by the renderer. Scene scripts run in QuickJS with
  a heap and time budget, and the renderer has a seccomp denylist, but nothing blocks its network
  or file access: Workshop content is untrusted.

**Deleted on 19/12/2026: Cosmic Dark** (built 16/12/2026; my call the next day: World of
Warcraft only, on the desktop and the lock; archived, then deleted to free the space). It was 27
clips, 15 for the main panel and 12 for the standing one; rebuilding it means going back to the
sources below. Built as `{landscape,portrait}/<category>/`: black holes, deep
space, planetary, night sky and one dark-nature clip. Sources are NASA's SVS (public domain), ESO,
ESA/Hubble, ESA/Webb and NOIRLab (CC BY 4.0, music excluded, so every audio track is dropped) and
one Wikimedia Commons clip (CC BY-SA 4.0). Each file is a derived re-encode (H.264 CRF 18, 30 fps
at most, 2560 x 1440 or 1080 x 1920, no audio), and its `<name>.json` beside it holds the source
page, the exact credit, the license, every transformation and the measurements. The pans over
Hubble and Webb photographs are marked as pans, not as observed motion. A loop that did not
close got a crossfade of its end into its start, or a ping-pong for the two slow zooms; the
check is SSIM(last frame, first frame) against SSIM(frame 0, frame 1), and every clip now wraps
within a few hundredths of an ordinary frame step. A subject too wide for a 9:16 crop (the
globes, the binary black holes) sits whole on black instead, which is invisible on those
backgrounds. The library is state like the photos, so none of it is in the tree.

**The collection, Azeroth** (16/12/2026, the only one since 17/12/2026): 30 World of Warcraft
clips in `animated/azeroth/` (19 landscape, 11 portrait, 19/12/2026), also what the lock plays ([lockscreen.md](lockscreen.md)),
fan-uploaded animations of Blizzard art (Night Elves, the Dark Portal, the Lich King) from
desktophut, for this desk only and never redistributed. The calm in-game zone recordings
(Teldrassil, Moonglade, Ironforge) exist almost only on the Workshop, which needs Wallpaper Engine
owned; moewalls hides its full files behind an ad redirect, so its 720p previews were not used.
A 1080p source stays 1080p: nothing is upscaled. Minorou's 150 Classic zone recordings
(Workshop collection 1675430395) have no direct download: Steam's public API lists each item's
size but no file URL (checked 17/12/2026), so the files come only through the Workshop depot, to
an account that owns Wallpaper Engine. Buying it and subscribing lands them in
`steamapps/workshop/content/431960/`, which the gallery already reads; third-party Workshop
downloaders sidestep that ownership and are not used.

**The second batch (18/12/2026)** added 21 clips from desktophut's Warcraft search, in new
categories (`classic`, `dragons`, `horde`, `landscapes`, `legion`, `lordaeron`, `the-war-within`).
Of the 30 there at 1080p or more, 9 were left out: a bitrate under 0.02 bits per pixel (blocky on
the panel), a site watermark too big to remove, a blurred upscale, a duplicate of a better copy, or
art that looks generated. Three small site marks were removed with `delogo`; the artists'
signatures stay. Every loop got a crossfade of its last second into its first (half a second
under 10 s), checked the same way as Cosmic Dark. The 720p phone versions were not used: the
6 portrait cuts come from the 1440p and 4K clips, framed as below.

**Trimmed on 19/12/2026**: the six brightest clips (Booty Bay, Ragnaros, the Illidari, Pandaria,
Shadowlands, Alexstrasza) clashed with a dark collection and the glass over it, and three of the
seven Lich King and Arthas clips made the draw repeat itself. All nine were deleted the same day;
their desktophut pages are the way back.

**A portrait clip is framed for the space under the band.** On the standing LG the glance band
([dash.md](dash.md)) covers the top 672 px of 1920, so a plain 9:16 crop put the huntress's face
behind the cards (seen 17/12/2026). The portrait cut now fits the subject into the free 1080 x 1248
under the band, cropped from the landscape clip. The strip above was first a blurred copy of the
whole frame at its own scale, and it met the sharp part in a hard line at y = 672 that showed
between the cards (19/12/2026). It is now built from the cut itself: its top row smeared upward
(`fillborders=mode=smear`), blurred and dimmed toward the top, with the sharp part fading in over
its first 200 px (a smoothstep alpha), so the colour runs on with no seam. Rejected on the way, in
the bake-off: a blurred copy at another scale (a ghost of the subject above it), a mirrored top
(it reflected the huntress's crescent into a second moon), and a 300 px zoom to hide the fade
under the cards (it lifted her face behind them).

**Native verticals** (19/12/2026): four of desktophut's phone versions, composed upright, play
full-bleed with no framing at all: Queen Azshara, a worgen and her wolf, Ardenweald and a synthwave
Dark Portal. They are 720x1280 at the source, so each frame went through Real-ESRGAN
(`realesrgan-ncnn-vulkan` from nixpkgs, model `realesr-animevideov3`, x2 on the Arc through Vulkan)
and lanczos down to 1080x1920; against a plain lanczos upscale it removes the compression blocks
and keeps the painted edges, at the cost of slightly flatter gradients. Ten were tried; the four
kept are those whose subject sits below the band. Bolvar, Illidan, Tyrande and Sylvanas put their
faces behind the cards, the Lich King and the huntress repeat art already here, and the second
Ardenweald is 0.8 Mbit/s.

**Performance.** What upstream does natively, and what is set here:

| Policy                     | How                                                                        |
| -------------------------- | -------------------------------------------------------------------------- |
| Pause under fullscreen     | `playback.fullscreen`, seeded on; read through `zwlr_foreign_toplevel`     |
| Plays while a game runs    | `playback.processEnabled`, seeded off since 19/12/2026 (measured below)    |
| Scene frame rate           | `weRender.fps`, 30 by default                                              |
| Audio                      | Muted by default, per output                                               |
| Hardware decode            | Automatic: Vulkan Video, then VA-API, then software (`SKWD_VK_DECODE`)     |
| Pause on lock or DPMS off  | Not in upstream; the lock covers the outputs, its effect still unmeasured  |

**What the clips cost under a game** (19/12/2026, World of Warcraft open, both panels playing,
three rounds of 40 s playing against 40 s paused, read from the xe driver's per-client fdinfo):

| Measure                                 | Playing          | Paused   |
| --------------------------------------- | ---------------- | -------- |
| Skwd-wall CPU                           | 3.1% of one core | 0.1%     |
| Skwd-wall video decoder (`vcs`, 1 of 2) | 8.6%             | 0        |
| Skwd-wall render engine (`rcs`)         | 0.4%             | 0        |
| Hyprland render engine (`rcs`)          | 7.4%             | 6.6%     |
| Card power (hwmon `card`)               | 107.5 W          | 110.2 W  |

The decode runs on the fixed-function video engine, which the game does not use, and the render
side adds about 1.2 points (0.4 for the clips, 0.8 for Hyprland composing the moving frame under
the glass) while WoW held its render engine near 43%, so the game was not GPU-bound. The card's
power moved with the game's scene more than with the clips: the difference is inside the noise.
So the per-process pause is off, and the clips play under a game; the fullscreen pause stays,
since a fullscreen window hides the clip anyway.

**Measured on the desk** (16/12/2026, Arc B580 on `xe`): 20 s per case after 6 s of warm-up, every
process of each backend summed. CPU from `/proc/<pid>/stat`, PSS from `smaps_rollup`, and the GPU
from the DRM `fdinfo` (`drm-cycles-*`, `drm-resident-vram0`), since `intel_gpu_top` does not support
`xe`. The videos are synthetic (`testsrc2` with noise, 30 fps, 10 to 25 Mb/s) on the main panel.

| Case                               | CPU  | PSS     | VRAM    | Render | Video engine |
| ---------------------------------- | ---- | ------- | ------- | ------ | ------------ |
| hyprpaper, two stills              | 0.0% | 69 MiB  | 177 MiB | 0%     | 0%           |
| Skwd-wall, two stills              | 0.2% | 7 MiB   | 0 MiB   | 0%     | 0%           |
| Skwd-wall, H.264 1080p             | 1.7% | 107 MiB | 97 MiB  | 0.4%   | 3.1%         |
| Skwd-wall, H.264 1440p             | 1.8% | 128 MiB | 122 MiB | 0.4%   | 5.1%         |
| Skwd-wall, H.264 4K                | 1.6% | 163 MiB | 176 MiB | 0.4%   | 10.9%        |
| Skwd-wall, HEVC 4K                 | 1.8% | 180 MiB | 194 MiB | 0.4%   | 8.3%         |
| Skwd-wall, 4K main plus 1080p side | 2.9% | 175 MiB | 223 MiB | 0.7%   | 13.5%        |
| Skwd-wall, the first pair, 4K      | 3.5% | 174 MiB | 326 MiB | 0.4%   | 31.7%        |
| Skwd-wall, the Cosmic pair, 1440p  | 3.6% | 103 MiB | 180 MiB | 0.7%   | 8.5%         |

The decode is on the hardware (the video engine is the one that works, the CPU stays under 3%),
and both screens share one `skwd-wall-vk`. Skwd-wall's stills draw from shared memory, hence no
VRAM. Not measured yet: a Wallpaper Engine scene, the fullscreen and game pause, the lock, a
suspend and resume, and frame times in a game.

**Diagnostics.**

```sh
systemctl --user status skwd-walld
journalctl --user -u skwd-walld -b
skwd-helm outputs                   # per connector: type, mute, volume, what is shown
skwd-helm hw-probe                  # the GPU report the renderer sees
hyprctl layers | grep -i skwd       # skwd-paper (stills), skwd-wall-vk (video, scenes)
```

**Known upstream issues** (16/12/2026): #169 the daemon can deadlock on its config lock and the
picker sticks on "loading" (restart the unit); #166 a 4K H.264 video can freeze through VA-API; #174
the GUI can crash when an arrow key is held; and the drawing transition misbehaves on NixOS with
symlinks (it fingerprints the model by inode), which is why it is held off.

**Later, the shell.** `skwd-helm` already covers what a Quickshell panel would need: `ui toggle`
for the gallery, `current --json` and `outputs --json` for what is shown, `pause` and `resume`,
`next` and `random --output`, `favourite`, and `watch` as the event stream. No QML for it yet.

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

**The captions are gone** (16/12/2026, my call): the shell no longer draws one in the corner. Each
photo's `<name>.json` stays beside it in the pool, as the record of its source and its credit, which
the ESA/Hubble frames (CC BY 4.0) ask for.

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
