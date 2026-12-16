# 0024. Live wallpapers come from Skwd-wall's prebuilt beta, hyprpaper stays as the fallback

The desk draws its wallpaper with Skwd-wall v2, taken from upstream's own flake as hash-pinned
prebuilt binaries and run as one home's user unit. hyprpaper stays installed and configured, started
only by hand, as the fallback. The laptop keeps hyprpaper alone.

- **Status**: accepted, to review when Skwd-wall leaves beta or by 2027-06-30
- **Date**: 16/12/2026

## Context

hyprpaper draws still images and nothing else. I wanted video wallpapers, Wallpaper Engine scenes
and a gallery to find new ones (Wallhaven, the Steam Workshop) without giving up the pools, the
captions (removed the same day) and the per-monitor draw that `wallpaper.nix` already does.

Skwd-wall is MIT, Rust, and the most complete FOSS option measured on 16/12/2026: per-output
wallpapers mixing stills and video, its own Vulkan renderer for scenes, Wallhaven and Workshop
browsing, a CLI (`skwd-helm`) and a JSON socket. It is also a beta: 1.0.0-beta.29 (10/11/2026),
19 open issues, among them a daemon deadlock (#169) and a 4K H.264 VA-API freeze (#166).

It is not in nixpkgs. Upstream's `nix` branch publishes a flake with binary packages, a NixOS
module and VM checks. The binaries are built on a private Forgejo runner; the release carries
SHA256SUMS, SBOMs and in-toto provenance, none of it signed, and the `nix` branch is pushed by a
script.

## Options

- **Upstream's flake, its packages only, and a Home Manager unit of my own.** The lock pins the
  branch, and fetchurl pins every tarball's hash, so nothing changes without a bump whose diff
  shows the new URL and hash.
- **Upstream's flake with its NixOS module.** Rejected: it puts the suite and the ~571 MiB model in
  `environment.systemPackages` and the unit in `/etc/systemd/user`, so every user of a machine
  gets the daemon (the laptop has two), it cannot drop the model, and its `ExecStart` omits the
  `--wait-for-session` the package's own unit passes.
- **Building from source.** Rejected for now: a private FFmpeg build, a prebuilt onnxruntime,
  git forks of iced, shaderc and a proprietary Steamworks library make it a packaging project.
  Upstream ships a source tarball, so this stays open.
- **mpvpaper.** Video only, no scenes, no gallery; upstream measured 1704 MiB against Skwd-wall's
  345 MiB for one video (its own README, not measured here).
- **linux-wallpaperengine.** Scenes only, no GUI and no catalog; in nixpkgs as an unstable snapshot.
- **awww (ex swww).** Stills and GIFs with transitions, no video and no scenes.
- **waywallen, we-layerd, wallr, phonto.** Narrower or younger than the case needs.

## Decision

Skwd-wall from `github:liixini/skwd-wall/nix`, its nixpkgs following unstable like the GPU stack
it loads, installed by `modules/home/desktop/skwd-wall.nix` and imported by the desk alone. Its
`config.json` is the GUI's state: merged before each start, never linked. Theming stays off,
because the palette is Stylix's (decision 0012).

The proprietary `skwd-deck-steamworks` backend is not installed, and no Steam API key is
configured yet: the Workshop starts as an import of what Steam already downloaded.

## Consequences

- Trust moves to one upstream author and her release machine; the lock is the review point.
- A bump is `nix flake update skwd-wall`, then a look at `nix/release.json`'s diff.
- The laptop's system is unchanged, byte for byte, by the install itself.
- A beta crash costs a restart (`Restart=on-failure`), and a bad release costs
  `systemctl --user start hyprpaper` until the lock is rolled back.
