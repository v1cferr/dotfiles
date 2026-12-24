# horizon

Modules: [`pkgs/horizon-launcher/package.nix`](../../../pkgs/horizon-launcher/package.nix),
[`pkgs/horizon-launcher/bump.nix`](../../../pkgs/horizon-launcher/bump.nix),
[`pkgs/horizon-shaders/package.nix`](../../../pkgs/horizon-shaders/package.nix),
[`modules/home/apps/horizon.nix`](../../../modules/home/apps/horizon.nix),
[`hosts/ex-b560m-v5/games.nix`](../../../hosts/ex-b560m-v5/games.nix)

[Horizon](https://playhorizon.dev) rewrites the Minecraft: Java Edition 26.3 client in Rust
(LGPL-3.0-or-later). It is the official launcher of that project, not a Mojang product, and it
ships no Mojang code or assets: after a Microsoft sign-in on an account that owns Java Edition, the
launcher downloads 26.3 from Mojang, runs "Prepare" with Mojang's Java 25, and installs the game.

## Where it comes from

The launcher comes from the GitHub releases of
[`horizon-rust/horizon`](https://github.com/horizon-rust/horizon/releases), which is where
[the releases page](https://playhorizon.dev/releases) links. Between 24/11/2026 and December GitHub
answered 404 for the whole org, and the project served unsigned `0.2.109-mirror.N` launchers from
its own mirror, `dl.playhorizon.dev`. The org is back, and on 24/12/2026 the mirror's launcher path
answered 404.

Each release carries `SHA256SUMS` and `SHA256SUMS.sig`, an Ed25519 signature over
`horizon release <tag>\n` followed by the list. On 24/12/2026 the signature of 0.2.124 verified
against a key already built into the `0.2.109-mirror.4` binary, and the tarball matched the signed
list. That check was made by hand: the bump pins the hash of what it downloads and does not verify
the signature.

[`horizon-launcher-bump`](../../../pkgs/horizon-launcher/bump.nix) scrapes
`playhorizon.dev/releases`, takes the first Linux tarball link (the page lists newest first), and
prefetches it. The page and not the GitHub API, because it stays the official pointer when the host
moves. A move still breaks the bump, since it only accepts links to that repository: from 10/12/2026
to 24/12/2026 it looked for the mirror's links and failed every night with an empty version, which
the nightly only warns about. The mirror tags carried letters, so the bump widens `versionChars`
([version bumps](../repo/version-bumps.md)).

Unofficial forks (the "offline" launcher that skips the license, the Android and iOS ports) are not
used.

## Why an FHS env and not autoPatchelf

The tarball is one dynamic binary, but it is only the first of four: at runtime it downloads the
game (`horizon-client`), Mojang's Java for Prepare, and a portable Rust toolchain for native mods.
All of them expect `/lib64/ld-linux-x86-64.so.2` and a normal `/usr/lib`. Patching the launcher
alone would leave the other three broken, and adding Vulkan and Wayland to nix-ld would leak them to
every generic binary. `buildFHSEnv` gives all four the same root, and everything the launcher spawns
inherits it.

`targetPkgs` covers what the binaries link or dlopen: Vulkan, EGL, Wayland, X11 and xkbcommon for the
window, ALSA, PulseAudio and PipeWire for sound, udev for gamepads, libsecret for the account keychain.
GPU drivers come from `/run/opengl-driver`, which the FHS env already binds.

## Two environment variables

| Variable                          | Value              | Why                                                               |
| --------------------------------- | ------------------ | ----------------------------------------------------------------- |
| `HORIZON_LAUNCHER_NO_SELF_UPDATE` | `1`                | Nix owns the launcher version; the store is read-only anyway      |
| `HORIZON_LAUNCHER_DESKTOP_EXEC`   | `horizon-launcher` | The launcher rewrites its menu entry on start, pointing at itself |

Without the second one, the entry the launcher writes to `~/.local/share/applications` points at
the unwrapped binary in the store: it runs outside the FHS env, and it goes stale on every bump.
That entry shares its file name with the package's own, so it shadows it; with the variable set,
both start the same wrapper.

The game Nightly is not pinned. It is the launcher's state, like the modpacks CurseForge unpacks,
and the launcher refreshes it about every 30 minutes.

## Where its data lives

| Path                                            | What                                                    |
| ----------------------------------------------- | ------------------------------------------------------- |
| `~/.local/share/horizon-launcher/`              | Settings, installed game versions, cache, server folder |
| `~/.local/share/horizon/`                       | The game folder: worlds, options, logs                  |
| `~/.local/share/icons/hicolor/*/apps/horizon.*` | Icons the launcher installs for the game window         |

All of it stays in `@home`, so worlds go into the snapshots and the backup. On first start the
launcher picked `~/.local/share/PrismLauncher` (left over from before CurseForge) as its Minecraft
folder; with no 26.3 there, it downloads from Mojang instead.

## Shader packs

Horizon loads two kinds of pack. Native `.hshader` packs are WGSL written for its own renderer;
Iris and OptiFine packs (Complementary, BSL, Photon...) go through a separate loader written from
the format's spec, and the launcher marks every one of them "Partly": some effects differ. Only
native packs are installed, picked on 04/12/2026:

| Pack          | Look                                                                  | License |
| ------------- | --------------------------------------------------------------------- | ------- |
| Lumina        | Real-time shadows, physical water, volumetric clouds; the best rated  | GPL-3.0 |
| Daybreak      | Shadows, reflections, colored light and bloom at the lowest GPU cost  | MIT     |
| Montarc       | Bright and colorful, colored light, its own Nether and End looks      | MIT     |
| Vivid Horizon | Vivid colors, volumetric clouds, rain that soaks the ground           | MIT     |

[`pkgs/horizon-shaders/`](../../../pkgs/horizon-shaders/package.nix) pins them from Horizon's
registry, [`horizon-rust/horizon-mods`](https://github.com/horizon-rust/horizon-mods): its
`index.json`, on `horizon-rust.github.io/horizon-mods`, lists every project with its versions,
newest first, each with the url and sha256 of its file in that repo's releases. The
[bump](../../../pkgs/horizon-shaders/bump.sh) reads the index and converts its sha256, so it
downloads nothing. It fails, instead of letting a pin rot, on an id that left the index, on a
revoked file or id, and on a url outside those releases. Adding a pack is one entry in
`sources.json` (its registry id) and an `update`.

The index used to sit on `dl.playhorizon.dev`, gone since 11/12/2026, so the bump failed until
24/12/2026. That day the new one was checked by hand the way the launcher does it: the root key in
the 0.2.124 launcher signs the roles, the registry role signs
`dl.playhorizon.dev/dist/registry.json`, and that list pinned exactly the index being served. The
bump does not repeat that check. All four packs were already on their newest version.

Each pack lands as `<id>.hshader`, never the versioned upstream name, because the game remembers
the active pack by file name and a bump must not switch it off. Home Manager links the files one
by one into `~/.local/share/horizon/shaderpacks/` (Horizon follows the symlinks), so the folder
stays writable for packs added by hand. Which pack is on, and each pack's options, are in-game
state: Options, Horizon Settings, Shader Packs.

## Only on the desk

`my.games.horizon.enable` is set in the desk's `games.nix` only. The T480s is not installed yet,
and its integrated GPU is a poor fit for a Vulkan renderer.
