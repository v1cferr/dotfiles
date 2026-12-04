# horizon

Modules: [`pkgs/horizon-launcher/package.nix`](../../../pkgs/horizon-launcher/package.nix),
[`pkgs/horizon-launcher/bump.nix`](../../../pkgs/horizon-launcher/bump.nix),
[`modules/home/apps/horizon.nix`](../../../modules/home/apps/horizon.nix),
[`hosts/ex-b560m-v5/games.nix`](../../../hosts/ex-b560m-v5/games.nix)

[Horizon](https://playhorizon.dev) rewrites the Minecraft: Java Edition 26.3 client in Rust
(LGPL-3.0-or-later). It is the official launcher of that project, not a Mojang product, and it
ships no Mojang code or assets: after a Microsoft sign-in on an account that owns Java Edition, the
launcher downloads 26.3 from Mojang, runs "Prepare" with Mojang's Java 25, and installs the game.

## Where it comes from

Since 24/11/2026 GitHub answers 404 for the `horizon-rust` org (no DMCA on record; the project
says it is not one). The launcher, the game builds and the signed catalog now come from the
project's own mirror, `dl.playhorizon.dev`. Mirror launchers (`0.2.109-mirror.N`) are not signed
with the release key; the first one packaged here matched the SHA-256 the releases page publishes.
Building from source is not possible while the repo is hidden.

[`horizon-launcher-bump`](../../../pkgs/horizon-launcher/bump.nix) scrapes
`playhorizon.dev/releases`, takes the first Linux tarball link (the page lists newest first), and
prefetches it. The tag carries letters, so the bump widens `versionChars`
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

## Only on the desk

`my.games.horizon.enable` is set in the desk's `games.nix` only. The T480s is not installed yet,
and its integrated GPU is a poor fit for a Vulkan renderer.
