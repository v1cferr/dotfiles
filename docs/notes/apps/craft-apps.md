# Craft apps: storytold's native PDF and office apps

Builder [`pkgs/craft/`](../../../pkgs/craft/mk-craft-app.nix), one folder per app under `pkgs/`
(`pdfcraft`, `wordcraft`, `gridcraft`, `deckcraft`). Modules: `modules/home/apps/media.nix`
(PdfCraft), `modules/home/apps/office.nix` (the office three).
Upstream: <https://github.com/storytold>, the ArtCraft team.

## Why they are here

The Craft apps are written from scratch in pure Rust (egui, rendering through wgpu), with no
Electron, no account and no telemetry, and each one ships a CLI plus an MCP server next to the GUI.

**PdfCraft** replaced Papers on 18/11/2026: a PDF reader AND editor (forms, annotations, signing,
OCR, merge/split), where Papers only read. It is the ONE PDF reader and the `application/pdf`
default. **CBZ was dropped with Papers, on purpose.** PdfCraft's `.desktop` declares only
`application/pdf`, and nothing on the machine is the `.cbz` default anymore. One reader, not two.

### The office three

WordCraft (`.docx`), GridCraft (`.xlsx`) and DeckCraft (`.pptx`) replaced OnlyOffice on
03/12/2026, a DIRECT swap with no fallback installed. Like OnlyOffice, OOXML is their own format,
not a conversion, so the reason OnlyOffice had won over LibreOffice still holds.

**They are alpha**, by upstream's own estimate WordCraft ~60%, DeckCraft ~55%, GridCraft ~50%,
and GridCraft lists "XLSX fidelity on real-world files" as still to be proven. A file that breaks
is a report upstream, and if the swap as a whole fails, the way back is reverting the
`feat(office)` commit (OnlyOffice is still in nixpkgs).

Each app gets ONLY the types its `.desktop` declares, so some formats lost their default:

| Type                   | Default now | Why                                                              |
| ---------------------- | ----------- | ---------------------------------------------------------------- |
| `.xls`                 | none        | GridCraft imports it (values and formulas) but does not claim it |
| `.odp`                 | none        | DeckCraft does not read ODF presentations                        |
| `.xlsb`, `.ods`        | GridCraft   | claimed, but imported as values only                             |
| `.csv`, markdown, html | `xdg.nix`   | claimed by the Craft apps, kept with VS Code and the browser     |
| EPUB                   | none        | it used to fall to OnlyOffice's 61-mimetype `.desktop`           |

Spellcheck: WordCraft and DeckCraft read the system's hunspell dictionaries through their own
variables ([spellcheck](../desktop/spellcheck.md#hunspell-dictionaries)).

**Document language: pt-BR first, en-US second; the interface stays in en-US.** WordCraft is the
only one with a saved default for new documents, `editing.defaultLanguage` in
`~/.config/wordcraft/ui.json`. The app rewrites that file, so `office.nix` MERGES the one key at
activation (the first entry of `my.spellcheck.languages`) instead of owning the file, and leaves
`detectLanguage` on so English text is still checked as en-US. WordCraft ignores the locale for
this (checked with `LANG`/`LC_*`/`LANGUAGE`), and accepts a partial `ui.json`, filling in the rest
on start. DeckCraft and GridCraft keep no such default: each run is checked in the language the
file marks it with.

## One builder, because one release layout

Not in nixpkgs, and a source build means compiling a large Rust workspace on every bump. Every
Craft app publishes the same `<app>-<version>-linux-x86_64.tar.gz`: an FHS prefix (`bin/<app>`,
`bin/<app>-cli`, `share/` with the `ai.storyteller.<app>.desktop`, icons and mime), linking only
glibc 2.35 and `libgcc_s`, plus a signed `SHA256SUMS.txt`. So
[`mkCraftApp`](../../../pkgs/craft/mk-craft-app.nix) builds all of them, and an app's folder is
only `package.nix` (a call with its `pname` and its extra libraries) plus `source.json`.

The builder also owns the bump: [`mk-craft-bump.nix`](../../../pkgs/craft/mk-craft-bump.nix) is the
`passthru.updateScript` of every app, so the Craft folders carry no `bump.nix` of their own
([version-bumps](../repo/version-bumps.md)). It is built WHOLE from unstable for the same glibc
reason as [ZapFast](zapfast.md#why-the-release-binary-and-not-the-flake), and lives outside
`localPkgs` because it is a function, like `mkVendoredBump`.

The wrapper puts what the binaries dlopen on `LD_LIBRARY_PATH`. The set every app names (read with
`strings` on the binary) is dbus, EGL/GL, `libwayland-client`/`-egl`, xkbcommon and the X11 set;
the rest is per app:

| App       | Extra runtime libs           | Why                                                      |
| --------- | ---------------------------- | -------------------------------------------------------- |
| PdfCraft  | `libxrender`                 | named by its binary, the others do not                   |
| WordCraft | `vulkan-loader`              | wgpu picks Vulkan first, on the Arc B580 it is the path  |
| GridCraft | `vulkan-loader`              | same as WordCraft                                        |
| DeckCraft | `vulkan-loader`, `alsa-lib`  | `libasound.so.2` is NEEDED, so it is a build input       |

**PdfCraft's OCR**: `share/pdfcraft/models`, the ONNX models of the built-in OCR. The binary looks
for them at `../share/pdfcraft/models` from itself, which the wrapper keeps true (`$out/bin`).
`pdfcraft-cli` is the headless tool (convert, combine, OCR, and `ui --control` to drive the app).

**PdfCraft's renderer is wgpu on GL**, not Vulkan: the binary names no `libvulkan`, and on the Arc
B580 it logs `adapter: ... (IntegratedGpu, Gl)`. `PDFCRAFT_RENDERER=gl` skips wgpu altogether if a
driver bump ever breaks it.

**The office three render through wgpu on Vulkan** (`backend: Vulkan` on the Arc B580, checked
03/12/2026), so the loader is on their path. WordCraft's own display setting defaults to `auto`
and picked X11 (XWayland) here (its log: `display: X11; the setting asks for auto`).

**Help > Check for updates is inert** in every app: it cannot rewrite the store. The bump is the
updater.

## Updating

`update`/`upgrade` does it: `<app>-bump` reads the tag from a HEAD on `/releases/latest` and the
sha256 from the release's signed `SHA256SUMS.txt`, so a no-op costs no download. Upstream releases
every few days, so each app is always on its latest release.
