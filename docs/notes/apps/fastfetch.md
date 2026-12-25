# fastfetch: boxes for a screenshot, and a logo that tumbles like donut.c

Module: [`modules/home/shell/fastfetch/default.nix`](../../../modules/home/shell/fastfetch/default.nix)

fastfetch is run to screenshot the rice for r/NixOS and r/unixporn, so what it shows is picked for
whoever looks at the picture: the nixpkgs pin, the Nix version and the closure size, the pieces of
the rice that fastfetch cannot detect (bar, launcher, prompt, editor), and no network address.

## What each box shows

| Box      | Rows                                                                                    |
| -------- | --------------------------------------------------------------------------------------- |
| nixos    | os, kernel, boot, nixpkgs, nix, inputs, dotfiles, packages, closure, gen, uptime, age   |
| desktop  | wm, bar, launcher, two displays, terminal, shell, playing, editor, font, themes, cursor |
| hardware | board, cpu, gpu, codec, fans, memory, swap, storage                                     |
| now      | load, glance, colors                                                                    |

A few of them are picked for a reason that does not show:

- **boot** takes Secure Boot from the declaration in `limine.nix`, not from fastfetch's guess at
  the EFI variable. **dotfiles** and **inputs** find the repo through `programs.nh.flake`, the
  repo path's single source of truth.
- **codec** reads the codec module's JSON, since the module itself prints the encoders and the
  decoders on two lines. **storage** is the btrfs module and not disk, for the chunk allocation.
- **fans** names the GPU's fan, which stops at idle (zero RPM mode), instead of letting it vanish.
- **playing** prints a dash when nothing plays, so the row, and the boxes' height, never go away.
- **load** comes from `/proc`: the cpuusage module samples, which added about 0.2 s to the fetch.
- **glance** reads the weather and this repo's CI from the glance-feed cache
  ([glance-feed.md](../desktop/glance-feed.md)), so nothing hits the network. The weather leaves
  the city out, since the picture is posted.

## The boxes

Each section is a box closed on both sides. fastfetch has no per-line suffix, and its format
padding counts bytes and not cells, so the right border is drawn from the key: save the cursor
(ESC 7), jump over the value column, print the border, and restore (ESC 8). The value then prints
in between. A value longer than the column (46 cells) overwrites the border, which is why the CPU,
the displays and the themes use trimmed formats.

Every module prints exactly one line, so the module list's length is the boxes' height. That is
what keeps the displays as one row per connector (fastfetch cannot sort displays, and the order
comes from `my.monitors`) and the font as kitty's declared one (`terminalfont` prints nothing
outside kitty, which shifted every row).

## The tumbling logo

The logo is drawn the way [donut.c](https://www.a1k0n.net/2011/07/20/donut-math.html) draws its
torus, and fastfetch cannot animate a logo, so every frame is rendered at build time by
[`spin-frames.py`](../../../modules/home/shell/fastfetch/scripts/spin-frames.py):

- The official snowflake becomes a solid slab: front and back faces, rounded off toward the
  outline so each face is a gradient and not a single glyph, plus a rim facing outward.
- It rotates about two axes at once at donut.c's pace (0.04 rad about X and 0.02 about Z per
  frame), which makes two turns about X for one about Z in 314 frames: the loop has no seam.
- Each surface point is projected with perspective into a z-buffer, and its brightness against a
  fixed light picks a character from donut.c's ramp, `.,-~:;=!*#$@`, with its `L*8` mapping.
- The characters take the [brand guide's](https://brand.nixos.org/documents/nixos-branding-guide.pdf)
  signature blues, Afghani `#4d6fb7` and Argentinian `#5fb8f2`. The PNG in `nixos-icons` still
  carries the older `#5277c3` and `#7ebae4`, so each lambda is recolored by which of the two it is.
- A frame is as tall as the boxes and twice as wide, since a cell is about twice as tall as wide.

The zsh wrapper prints the boxes with the first frame as the logo, so fastfetch reserves exactly
its space, and then redraws the frames over it from the bottom of the output until a key. The key
goes on to the prompt.

## The layout follows the terminal

| Terminal                                                     | What prints                                            |
| ------------------------------------------------------------ | ------------------------------------------------------ |
| 157+ columns, taller than the boxes, a terminal on both ends | the spinning logo and the boxes                        |
| 64+ columns                                                  | the boxes alone                                        |
| narrower                                                     | the plain list, from the same modules in another style |

A logo taller than the window breaks fastfetch, which draws the logo first and climbs back up to
print the boxes beside it; a scrolled screen cannot be climbed. Arguments (`fastfetch --help`) and a
redirected output skip the animation.

## The greeting in every new terminal

A new terminal opens with a small fetch of its own (`greeting.jsonc`), never the full one: the
boxes take 1.2 to 1.9 s and the logo spins until a key, which would hold every shell. Measured on
the t480s, on battery, 25/12/2026:

| What                                 | Time          |
| ------------------------------------ | ------------- |
| the full fetch                       | 1.2 to 1.9 s  |
| its `closure` row                    | ~1.1 s        |
| `packages` / `wm`, each on its own   | ~200 / 130 ms |
| the greeting                         | 13 ms         |
| `cat` of a cached greeting           | 5 ms          |
| zsh starting, without the greeting   | ~320 ms       |

- **Live and not cached**: a cache would save 8 ms and add a staleness to manage.
- **Only instant modules** go in it. `packages`, `wm` and any `command` row stay out.
- **First in `.zshrc`**, so it is on screen while the rest of the shell loads.
- **Once per TTY**: `FASTFETCH_GREETED` holds the TTY that was greeted, so `exec zsh` and subshells
  stay quiet, while a new tab, split, tmux pane or SSH login (each a new TTY) prints it.
- **Never** in `zsh -c`, with a redirected input or output, under 70 columns or 16 lines, or in
  Orca's terminals, where agents read the output.
