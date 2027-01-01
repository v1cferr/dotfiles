# hydralauncher

Modules: [`pkgs/hydralauncher/package.nix`](../../../pkgs/hydralauncher/package.nix),
[`modules/nixos/gaming/hydralauncher.nix`](../../../modules/nixos/gaming/hydralauncher.nix),
[`modules/home/apps/hydralauncher.nix`](../../../modules/home/apps/hydralauncher.nix),
[`modules/home/apps/hydralauncher/sync.py`](../../../modules/home/apps/hydralauncher/sync.py),
[`modules/home/apps/hydralauncher/icons.py`](../../../modules/home/apps/hydralauncher/icons.py)

[Hydra](https://github.com/hydralauncher/hydra) is a game launcher with its own BitTorrent client.
Since 5.0 ("Hydra Neo") it is a native Rust app and no longer Electron, source-available under
Apache 2.0 with the Commons Clause (4.x was MIT). The repo repackages the official AppImage, the
same pattern as [`stack-wallet`](crypto.md) and [`curseforge`](curseforge.md).

## Why not nixpkgs' `hydralauncher`

On 01/11/2026 the stable channel had 3.9.5 and unstable 4.1.6, while upstream was on 4.3.0. The
user wants it on the latest release, so it lives on the third layer of the version strategy:
[`hydralauncher-bump`](../../../pkgs/hydralauncher/bump.nix) runs on every `update`, see
[version bumps](../repo/version-bumps.md).

The bump costs two small requests and no download: the redirect of `/releases/latest` gives the
tag, and the `manifest.json` in that release, the one its own updater reads, names the AppImage (a
commit hash is part of the name) and carries its sha512 in base64, already the body of the SRI
hash. The repo also releases a Steam Deck plugin (`decky-v*`), which its workflow never marks as
latest. The URL is versioned, so the package stays in the `packages` check, unlike curseforge.

**Upstream deletes old releases.** On 30/12/2026 every 4.x release and 5.0.0 to 5.0.2 were gone from
GitHub, so the pinned 4.4.3 answered 404 and CI failed on every commit while this machine, with the
file in its store, still built. A 404 on this package means a bump is due.

## What the sandbox needs added

The AppImage bundles `umu-run`, which Hydra uses to start Windows games through Proton. It is a
`#!/usr/bin/env python3` zipapp, and the AppImage FHS ships no Python, so the package adds
`python3` through `extraPkgs`. `libva` and `libepoxy` are there because the bundled FFmpeg and
WebKitGTK link them and leave them to the distro (`ldd` inside the FHS, 30/12/2026).

## From 4.x to 5

Hydra 5 keeps its data in `~/.config/hydralauncher-native` and, on its first start only, copies the
4.x database (library, session, settings, downloads) from `~/.config/hydralauncher`, which it never
writes to. That leaves four things for this repo:

- **The prefixes stay where they were.** `defaultWinePrefixPath` is pinned to the 4.x folder's
  `wine-prefixes`, so the subvolume, the backup exclude, the save links of `my.games.saves` and
  `hydra-offline` keep one root. `~/.config/hydralauncher` is therefore NOT leftover state.
- **The sync must not create the new database first**, or Hydra would find one and skip the import,
  an empty library. Until the first start it syncs the 4.x one, and the import carries the result.
- **The two LevelDBs lock differently.** Hydra 5 uses `rusty-leveldb`, which holds `LOCK` with
  `flock`; plyvel takes an `fcntl` lock, and neither sees the other. Measured on 30/12/2026: plyvel
  opened a database whose `flock` was held. The sync takes the `flock` itself, so a second launch
  still skips instead of writing under the running app.
- **Closing quits.** On Wayland the window hidden in the tray never comes back
  ([#3429](https://github.com/hydralauncher/hydra/issues/3429), reported on Hyprland), so
  `preferQuitInsteadOfHiding` is pinned. It means a download stops when the window closes; drop
  the pin once that is fixed.

Tested on 30/12/2026 in a throwaway home with a copy of the library, session removed: 27 games and
14 sources imported, all 14 matched, and the sync skipped with the app open. A game launch and the
signed-in session were not part of that test.

Hydra 5 sends usage events (on by default, off in its settings, the `usageAnalytics` preference).

## The torrent port is open end to end

A peer that cannot dial in only downloads from the peers it dials itself, which on a thin swarm is
most of the speed lost. Hydra's libtorrent (2.1, in `hydra-native`) listens on **5881**, TCP and
UDP, hard-coded (`DEFAULT_TORRENT_PORT` in `services/torrent.rs`) with no setting to move it. Two
places have to agree on that number:

- **The host**: [`modules/nixos/gaming/hydralauncher.nix`](../../../modules/nixos/gaming/hydralauncher.nix)
  opens it in the NixOS firewall, to everyone, since peers come from anywhere.
- **The router**: the `hydra_torrent` redirect DNATs 5881 to the desktop. The router runs no UPnP,
  so nothing opens it on the app's behalf. Measured on 01/11/2026 with a download running: 883 TCP
  and 8105 UDP packets through that DNAT, a swarm that could not reach this host before.

**IPv4 only, measured on 4.x.** The desktop has a public IPv6 and a `hydra_torrent6` rule accepted
5881 into the LAN for a few hours on 01/11/2026, and its counters stayed at zero: Hydra's libtorrent
binds 5881 on each IPv4 address only (`ss -lntu`: 192.168.1.10, lo, the Docker bridges, no IPv6
socket). The rule opened a port nobody answers, so it was removed. If a release starts listening on
IPv6, the rule comes back with NO destination address: the kernel announces the swarm from its
temporary (privacy) address, which rotates, so a rule pinned to one address goes stale within a day.
Hydra 5's source asks for `[::]:5881` as well (`validation.rs`), not yet measured on a real
download.

[`router-ssot`](../repo/router-ssot.md) fails when the router's mirror loses the redirect or
carries another number. Rollback on the device: `uci delete firewall.hydra_torrent`, then commit
and reload.

Everything else about speed is already parallel: a torrent pulls from every peer at once, and a
direct download (gofile and friends) is split into 8 ranges by the app. Those limits are
constants in the source, not settings. Past an open port, what adds speed for free is choosing the
option with more seeders, or a direct download over a torrent on a thin swarm.

## Where the games live

Hydra installs each Windows game through `umu-run` (UMU-Proton plus the Steam Runtime, downloaded on
the first install) into a Wine prefix of its own, `~/.config/hydralauncher/wine-prefixes/<steam
id>`, and the installed game sits inside that prefix. Native Linux games skip Proton and stay in the
folder chosen by their installer. The repacks Hydra downloads go to the folder set in its settings,
`~/Games/Hydra` here. That folder is pinned by the same launch sync, as the `downloadsPath` key of
`userPreferences` (one of the preferences it pins, with the prefixes' root, GameMode, MangoHud and
the default Proton): one changed in the app goes back on the next cold start, since a download
outside the subvolume would land in the snapshots and the backup.

Both are tens of GiB per game and re-obtainable, so both are out of the hourly @home snapshots
(nested subvolumes, through `my.disk.subvolumes` in the home module) and out of the backup (the
prefixes through `my.backup.exclude` in the NixOS module, the downloads with the rest of `~/Games`).
umu's own Steam Runtime, `~/.local/share/umu` (Runtime 3 for UMU-Proton 10, plus Runtime 4 once a
GE-Proton 11 runs), gets the same treatment since 06/12/2026: about 800 MiB per runtime that umu
updates in place and downloads again on its own. A prefix created before that is a plain directory,
and the activation only warns about it: `convert-to-subvolume` is the deliberate way, as for any
other path in that list.

Why not hand the install to another runner, considered on 01/11/2026: Hydra has no setting for
one, it always spawns `umu-run`, and taking the process away from it loses the playtime and cloud
saves it watches. Since 06/12/2026 Hydra is the ONLY home for games outside Steam and Battle.net:
the repacks that sat in Bottles moved here, and Bottles left the repo
([decision 0021](../../decisions/0021-wine-games-through-umu.md)).

## Declared executables

A game Hydra did not download (a repack already on disk) runs once its library entry points at the
`.exe`. That pointer is the entry's `executablePath` in the LevelDB, what the game page's "Select
executable" writes, and the sync pins it from `my.games.hydra.executables`
(`hosts/<host>/games.nix`), keyed `steam:<id>` by the id in the game's Hydra URL. The library ENTRY
itself is the app's, from the catalog and the account, so a game is added to the library once in the
app; until then the sync reports it (`... is not in the library; add it in Hydra first`) and pins it
on the next launch.

The .exe can live anywhere, the Windows disk included: the prefix is always
`wine-prefixes/<steam id>` on btrfs, and only the game folder sits on NTFS. Saves are pulled out of
the prefix by `my.games.saves` into `~/.local/share/game-saves`, which the backup keeps
([games disk](../boot-and-storage/games-disk.md#saves-outside-the-prefixes)).

## Native Linux games

The RuTracker Linux source listed above provides native builds, so Hydra skips umu and Proton and
runs the selected executable directly. When an unpatched binary expects a conventional FHS, the
[NixOS wiki](https://wiki.nixos.org/wiki/Steam#FHS_environment_only) recommends `steam-run`.
Adding its libraries globally to `nix-ld` was rejected: that would make every downloaded binary
share a workaround only this game needs. The wrapper lives beside the game's declaration in
`hosts/ex-b560m-v5/games.nix` and uses `osConfig.programs.steam.package.run`, the same FHS as the
system Steam, including its configured fonts and graphics libraries.

On 28/12/2026, Slay the Spire 2 (`steam:2868840`) failed to create either display server because
Godot could not load Xlib or XKBcommon. Its declared wrapper runs
`steam-run ./SlayTheSpire2 --rendering-driver opengl3` from the game directory; this reached the
main menu on the Arc B580. OpenGL is the measured default, not a claim that Vulkan cannot work.

On 29/12/2026, Victoria 3 (`steam:529340`) also reached the main menu through `steam-run`. Outside
the FHS, `ldd` found `libX11.so.6` and `libz.so.1` missing. Its wrapper runs the package's `start`
script, which enters `game/` before executing `binaries/victoria3`. Mesa printed `vdrm` connection
warnings, but rendering worked on the Arc B580.

### A broken native installer

The same package's YAD Simple Installer showed `No permissions for the specified path` while its
path was `(None)`; it requires an existing writable directory. After that, its bundled `zstd`
would not start without `liblz4.so.1`, and the payload's magic bytes identified XZ rather than
Zstandard. Extracting the payload with `xz -dc | tar -x` worked on 28/12/2026.

Victoria 3's installer had the same XZ payload. On 29/12/2026 its bundled YAD failed even under
`steam-run`, lacking `libgtk-3.so.0`, so the same manual extraction bypassed the GUI too.

Those are defects in this repack, not Hydra preferences, so no global extractor override is
declared. A fixed package or another download option is the clean prevention; manual extraction
is only a per-package fallback.

## The runner: GE-Proton

Hydra lists as runners the Proton folders it finds under each Steam root's `compatibilitytools.d`
(and `steamapps/common`), and passes the one picked, globally or per game, to umu as `PROTONPATH`.
Out of the box that is only the `UMU-Proton` umu downloads. The Proton-GE Steam gets through
`programs.steam.extraCompatPackages` is invisible to it (an env var only Steam reads), so the home
module links the same package to `~/.local/share/Steam/compatibilitytools.d/GE-Proton`. The name
carries no version, so a bump never strands a game's choice on a folder that is gone. Hydra 5 lists
only real folders, so the link is missing from its picker, but the pinned default below still
resolves through it. `proton-ge-bin` comes from unstable (layer 2): on 06/12/2026 stable had
GE-Proton11-1 and unstable 11-15.

GE-Proton is also the global default, pinned by the launch sync as the `defaultProtonPath` key of
`userPreferences` (the settings page's "default Proton version"). Hydra checks it at each launch and
falls back to its own UMU-Proton if the path is gone, so the unversioned link is the right value. A
game's own runner choice still wins over it. Measured on 06/12/2026, UMU-Proton 10 starts on
**fsync**, not on the `/dev/ntsync` the kernel loads (`modules/nixos/gaming/steam.nix`); GE uses
ntsync by default since 10.10, with no variable (`PROTON_USE_NTSYNC` is obsolete). GE 11 needs Steam
Runtime 4 (tool appid 4183110), which umu downloads on its first launch.

## Performance defaults

What applies to every game, all declared:

| Setting                           | Where                        | Why                                                            |
| --------------------------------- | ---------------------------- | -------------------------------------------------------------- |
| GE-Proton, ntsync                 | the runner, above            | the sync primitive the kernel offers, and the newest fixes     |
| `MESA_SHADER_CACHE_MAX_SIZE=10G`  | wrapper, `--set-default`     | Mesa caps at ~1 GiB; umu gets no raised cap the way Steam does |
| GameMode (`autoRunGamemode`)      | `userPreferences`, pinned    | the performance hold plus the game fence                       |
| MangoHud (`autoRunMangohud`)      | `userPreferences`, pinned    | the overlay set up in `apps/mangohud.nix`                      |
| VRR, tearing for fullscreen games | Hyprland (`desktop/hypr.md`) | `vrr = 1` plus `immediate` on the game rule                    |

ReBAR, which Intel treats as required on Arc, is on: the B580 exposes a 16 GiB BAR (06/12/2026).
Both GameMode and MangoHud are Hydra's own toggles: it puts `gamemoderun` in front of the
command and sets MangoHud itself, and finds both on the PATH it spawns from
(`/run/current-system/sw/bin` and the per-user profile). A game's own toggle can only add one, so
with both on globally the per-game switches have nothing left to do.

### Per game only

Each of these helps some games and breaks others, so none is global. They go in the game's
**launch options**, Steam syntax: leading `VAR=value` pairs become the environment, and
`%command%` stands for the game. A value there also beats the wrapper's defaults.

| Launch option                                           | Use it for                                                                     |
| ------------------------------------------------------- | ------------------------------------------------------------------------------ |
| `PROTON_ENABLE_WAYLAND=1 %command%`                     | GE only: Wine's Wayland driver, no XWayland hop; some games break input/sizing |
| `PROTON_ENABLE_WAYLAND=1 PROTON_ENABLE_HDR=1 %command%` | HDR; Intel's HDR is still experimental                                         |
| `DXVK_FRAME_RATE=175 %command%`                         | a cap a few fps under 180 Hz for a DX9 to DX11 game (DXVK)                     |
| `VKD3D_FRAME_RATE=175 %command%`                        | the same for a DX12 game (vkd3d-proton)                                        |
| `PROTON_NO_NTSYNC=1 %command%`                          | only as a workaround for a game that misbehaves on ntsync                      |
| `WINEDEBUG=+seh %command%`                              | debugging a crash: turns a log channel back on                                 |

Not worth setting on this hardware: `PROTON_ENABLE_NVAPI` and the `PROTON_DLSS*`/FSR4 upgrades
(NVIDIA and AMD only), `DXVK_ASYNC` and `DXVK_STATE_CACHE` (gone since DXVK 2.x, whose GPL
the ANV driver supports). For DX12 games, try the DX12 renderer first: on the B580 it has measured
ahead of DX11 and Vulkan. XeSS runs on its DP4a path under Proton; Intel's XMX forwarding was not
merged upstream as of 12/2026. gamescope is not installed: Hyprland already does VRR, tearing and
HDR, and nested gamescope on Intel under Hyprland still has open crash reports.

## Proton's log is silenced in the wrapper

Hydra spawns every game with `PROTON_LOG=1`, hard-coded (`umu.rs`), with no global setting to turn
it off (a per-game `PROTON_LOG=0 %command%` launch option works, but has to be repeated per game).
For Proton that means `WINEDEBUG=+timestamp,+pid,+tid,+seh,+unwind,...` plus DXVK and vkd3d at
`info`/`warn`, all into `~/steam-<id>.log`. Under Cyberpunk 2077 on 01/11/2026 the `+unwind`
trace alone wrote **26 MiB/s**: 3.9 GiB in the first minutes, eating disk, I/O and CPU from the
game and landing in the @home snapshots.

Proton only `setdefault`s those variables, so a value already in the environment wins. The wrapper
sets `WINEDEBUG=-all`, `DXVK_LOG_LEVEL=none` and `VKD3D_DEBUG=none`, and moves the log that remains
(a short header) to `~/.config/hydralauncher-native/logs` via `PROTON_LOG_DIR`. They are
`--set-default`, so debugging a game is launching the app with the channels wanted, e.g.
`WINEDEBUG=+seh hydralauncher`.

A black screen on a first launch is not this: DX12 games compile their pipelines first
(`vkd3d-proton: Pipeline ... does not exist` in the log, the game thread at several cores), and
Cyberpunk sat on black for a few minutes before its menu.

## The games' icons in the bar

Hydra shows its games' icons from URLs and installs none of them into the icon theme, so until
01/01/2027 the bar drew the neutral cube for any game Steam had not installed itself. Two pieces:

- **The icon**: `hydralauncher-icons` (`icons.py`) caches the whole library as PNGs in
  `~/.cache/hydralauncher-icons`, with an `index.json` from `<shop>:<id>` to the file. An icon
  chosen in the app (`customIconUrl`) wins over the catalog's. It reads a COPY of the LevelDB, since
  the app holds the real one, and downloads only what is missing.
- **The game behind a window**: Hydra writes each running game's process to
  `~/.config/hydralauncher-native/overlay-sessions.json` as it starts. The bar
  ([`GameIcons.qml`](../desktop/bar.md)) matches it against the window's process and its ancestors,
  since the window of a wrapped game belongs to a child (`bwrap`, then `victoria3`).

A user path unit runs the cache on every change of that same file, so a game added to the library
minutes ago gets its icon the first time it opens; the service also runs at login. The cache is
disposable: `systemctl --user start hydralauncher-icons` rebuilds it, and its journal names any icon
that failed. The library names Steam's older CDN, which answered 404 for 1 of the 27 games
(01/01/2027), so the addresses are rewritten to the newer host, which had all of them.

## Installing a repack offline: `hydra-offline`

Repack installers are where pirated games carry malware: the June 2026 RenEngine/ARC stealer
campaign (400k+ machines) rode on them, and one report names DODI as a channel. Hydra runs the
installer itself, online and with access to the whole home, and has no hook to wrap that step.
`hydra-offline` is the manual alternative:

```sh
hydra-offline ~/Games/Hydra/<repack>/setup.exe <steam-id>
```

It prepares `~/.config/hydralauncher/wine-prefixes/<steam-id>` online first (umu's runtime and a
`wineboot`, only Proton's own code), then runs the installer under GE-Proton inside a bwrap network
namespace (`--unshare-net`): no route out, measured on 06/12/2026 (`ping` inside the prefix fails
with "transmit failed"). The steam id is the one in the game's Hydra URL. Then, in Hydra, set the
game's executable to the installed `.exe` inside that prefix, and it launches from the same prefix.

It isolates the network only, not the filesystem: an installer still sees the home. What it
stops is the stealer's exfiltration and second-stage download at install time. A game that phones
home when it runs is a separate matter.

## Hydra games in Steam

Hydra can add a game to Steam as a non-Steam shortcut on its own (the game's menu, "Add to
Steam"). That is how a Hydra game shows up in Big Picture and in the Moonlight app list, without
Steam ROM Manager.

## The internal self-updater does not work

It swaps the AppImage file named by `$APPIMAGE`, which the extracted package never sets, so it
reports a manual install and leaves the store alone. Updating is `update`/`upgrade`, like everything
else.

## The download sources are declared

What Hydra lists for each game comes from download sources, JSON lists the community publishes.
The module declares them as a query on the [library.hydra.wiki](https://library.hydra.wiki/sources/)
catalog (`api.hydralibrary.com/sources?status=Trusted`, NSFW always dropped) plus an `extra` list
of loose URLs, minus an `exclude` list. The catalog decides what Trusted means, so a source it
demotes leaves on the next launch, the same way one removed from the module would.

The catalog's labels are Trusted, Safe For Use, Use At Your Own Risk and NSFW; Trusted plus Safe For
Use is what the community guide recommends. Two deviations from the plain Trusted query:

- **`exclude`: DODI.** It stays Trusted in the catalog but has been `DEAD` in the app since
  01/11/2026, and the June 2026 stealer report names it, so the sync dropped it on 06/12/2026
  instead of re-adding it on every launch.
- **`extra`: RuTracker Linux** (Safe For Use), the one source that lists only native Linux builds,
  games that skip Proton entirely.

Hydra keeps them in its LevelDB (`hydra-db`), under the `downloadSources` sublevel
(`!downloadSources!<id>`), with an id it makes up. Since 5.0 no source goes through its API: the app
downloads each URL and matches it on this machine. `sync.py` writes the record the app's own "add"
writes (`download_sources/mod.rs`), and the app fetches it on its next refresh, at startup.

It runs from the wrapper the module puts around `hydralauncher`, before the app starts:

- **The app open** holds the database's lock. The sync skips, and a second launch only focuses the
  running window anyway, so the next cold start catches up.
- **The catalog not answering** skips the sources, asked before the DB is opened: an empty
  answer must not read as "declare nothing" and wipe the list.
- **One source failing** to download is the app's to report, as `FAILED` in its settings. A run that
  skipped the sources or missed a declared game exits 1 and the wrapper sends a notification. The
  app opens either way.
- **By hand**: `hydralauncher-sync`, with the app closed, prints what it added or removed.

The format is internal to Hydra, so a release that changes it breaks the sync loudly (an exception,
a notification), not silently.

Hydra 5 imports the sources an older version kept on the account, once per account. The declared
list is still the source of truth: the next sync removes what it does not name.

## The login scheme is declared, not registered

The `.desktop` (`hydra-neo.desktop`, after the window's app id) claims
`x-scheme-handler/hydralauncher`, but `~/.config/mimeapps.list` is managed by home-manager, so the
default is declared in the module instead of being left to the app. State lives in
`~/.config/hydralauncher-native`, listed in
[`persistence.nix`](../../../modules/home/persistence.nix) beside the 4.x folder that holds the
prefixes.
