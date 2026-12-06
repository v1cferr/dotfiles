# Apps and MIME associations

`modules/home/apps/media.nix`, `office.nix`, `mangohud.nix`, `openal.nix`.

home-manager merges `defaultApplications` from EVERY module into a single `mimeapps.list`, so
these modules each declare only their own types and the result composes. `modules/home/desktop/xdg.nix`
holds the browser plus text/code, and `modules/home/apps/curseforge.nix` holds the URL schemes.

## Media: Oculante plus PdfCraft

Oculante (images) since 19/11/2026, picked for light, fast and modern: Rust/egui drawn on the
GPU, the same family as PdfCraft. Its closure is 347 MiB against Gwenview's 1850 MiB (Loupe 1060,
qView 843, swayimg 213 but keyboard only). It reads AVIF/HEIF/JXL/SVG/PSD/EXR/RAW natively.
`kimageformats` plus `qtimageformats` STAY: Dolphin needs them for the thumbnails.

Documents went Okular, then Papers (GNOME's GTK4/libadwaita reader), then on 18/11/2026
[PdfCraft](craft-apps.md), a native Rust reader AND editor. It is the ONE reader, for PDF only: CBZ
left with Papers and has no default. No EPUB default is declared either, and since OnlyOffice
left (03/12/2026) no installed app claims EPUB at all. Readest (Tauri + Next.js) was tried as a second reader for EPUB and dropped:
one reader on the machine, not two. JoPDF was considered and rejected: it is proprietary, from an
unidentified vendor, ships only as a `.deb` and is not in nixpkgs.

mpv is configured through its `programs.*` module, so it stays idiomatic: `hwdec = "auto-safe"`
decodes on the GPU when that is safe, and `vo = "gpu-next"` is the modern output, with better
HDR/tone-mapping on Wayland. mpv is THE player and the default for every video and audio type
since 19/11/2026: `uosc` replaces the bare OSC with a modern GUI, `thumbfast` adds seek-bar
thumbnails and `mpris` feeds the media keys. VLC was dropped: its 3.x UI runs through XWayland and
its GPU decode and HDR trail mpv's `gpu-next` on the Arc B580.

### ALWAYS use shared-mime-info's CANONICAL type

An ALIAS does not match in the lookup and the entry dies in silence. Three cases hit here:

| Wrong (alias)     | Right (canonical)           | What broke                                        |
| ----------------- | --------------------------- | ------------------------------------------------- |
| `image/heic`      | `image/heif`                | .heic never reached the viewer                    |
| `image/x-psd`     | `image/vnd.adobe.photoshop` | the viewer's `.desktop` declared only the alias   |
| `video/x-msvideo` | `video/vnd.avi`             | .avi never matched the declared player            |

Two more that are easy to miss: `image/vnd.microsoft.icon` (.ico) is not declared by every
viewer's `.desktop`, and the AUDIO types all have to be listed explicitly, because
otherwise whatever `.desktop` claims them wins, so the choice is not declared.

## Office: the Craft apps

Since 03/12/2026 WordCraft, GridCraft and DeckCraft own `.docx`, `.xlsx` and `.pptx`, each with
only the types its own `.desktop` declares; the why, the alpha caveat and the gaps are in
[craft-apps](craft-apps.md#the-office-three). OnlyOffice came before them, picked over
LibreOffice because OOXML is its native format; LibreOffice is native in ODF and CONVERTS OOXML.

**The fonts come from `modules/nixos/desktop/fonts.nix`** (corefonts plus vista-fonts), so a
`.docx` keeps its Microsoft metrics. See [`fonts.md`](../hardware/fonts.md).

## OpenAL: the mute-game fix

`xdg.configFile."alsoft.conf"` forces the PulseAudio backend. It is read by ANY OpenAL-soft, the
one bundled with a game included.

Without it, the OpenAL 1.18.2 that ships with the HashLink/Heaps games (Northgard, Dead Cells,
Evoland) has no `pipewire` backend, since that only arrived in 1.20+, and inside the Steam
runtime's sandbox it falls into the wrong ALSA device and goes MUTE. `pulse` connects to the
`pipewire-pulse` socket, so sound comes out on the default sink.

## MangoHud

The config is 100% declared, generating `~/.config/MangoHud/MangoHud.conf`. The INJECTION into the
game comes from `MANGOHUD=1`, which umu-games (`game <program>`) and Hydra (`autoRunMangohud`) set;
this module only CONFIGURES the overlay. Proton maps `$HOME`, so the overlay reads this conf. The
show/hide toggle is Shift(right)+F12.

**Caveats of the `xe` driver on the Arc B580**: `gpu_power` will probably be EMPTY, because the
card exposes no INSTANTANEOUS power through hwmon, only the energy counters (`energy1_input`,
`energy2_input`) and the cap. A reader that wants watts has to derive them from two energy
readings, which is what the bar does and MangoHud does not. `gpu_fan` is a different case and an
older claim here was wrong: `fan1_input` does exist and the bar reads it, so the figure should
appear, reading zero whenever the card is in its zero RPM idle. `gpu_mem_temp` is fine, the
sensor exists. The ones left on break nothing either way.

`cpu_power` does work here, through RAPL on the i5-11400.
