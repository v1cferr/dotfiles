# umu games

`modules/home/apps/umu-games.nix`. Windows LAUNCHERS (today Battle.net and the games it starts) run
through `umu-run` with GE-Proton, one prefix each under `~/Games/prefixes`. A plain game goes to
Hydra instead ([its declared executables](hydralauncher.md#declared-executables)), so the split is
simple: Hydra holds games, umu-games holds launchers Hydra cannot run. Why umu and not Bottles:
[decision 0021](../../decisions/0021-wine-games-through-umu.md).

## Declaring a program

Two attrsets, in the module (what every host that plays has) or in `hosts/<host>/games.nix`:

```nix
my.games.wine.prefixes.battlenet.env = { WINE_SIMULATE_WRITECOPY = "1"; };

my.games.wine.apps."Hearthstone" = inPrefix "battlenet" "Program Files (x86)/Battle.net/Battle.net.exe" // {
  arguments = [ "--exec=launch WTCG" ];
  icon = (inGame "Hearthstone" "Hearthstone.exe").path;
};
```

- `inGame <target> <exe>` finds the program inside a game that `my.games.linked` already links, so
  the prefix comes from the link's key and a typo fails at eval. `inPrefix <prefix> <exe>` is for a
  program inside `drive_c` that is not a linked game, such as a launcher. Both come from
  `config.lib.games`.
- `arguments` is a LIST, one element per argument, with no shell splitting: Bottles' string
  `--exec="launch WTCG"` is the single element `--exec=launch WTCG`.
- `gamemode` and `mangohud` default to on, the same as the Battle.net bottle had.

## Commands

| Command                                          | What it does                                                         |
| ------------------------------------------------ | -------------------------------------------------------------------- |
| `game <program>`                                 | starts a declared program (the slug: `world-of-warcraft`)            |
| `game`                                           | lists the declared programs                                          |
| `game-install <prefix> <installer.exe> [args]`   | creates the prefix (`wineboot -u`) and runs the installer in it      |

Each program also gets a launcher entry, `game-<slug>.desktop`, whose icon is extracted from the
exe into `~/.local/share/icons/games/` on activation (best effort: with the Windows disk unmounted
it stays generic until the next rebuild).

## How a launch runs

1. The orphan sweep from Bottles' launcher: processes of the prefix whose wineserver died hold a
   ghost tray icon, so they are killed when no wineserver is alive. Proton hands Wine the prefix as
   `<dir>/pfx/`, so the sweep matches that spelling too.
2. `WINEPREFIX`, `GAMEID=umu-<prefix>`, `PROTONPATH` (the GE link), quiet Wine/DXVK/vkd3d logs and a
   10 GiB Mesa shader cache, then the prefix's `env`.
3. `UMU_CONTAINER_NSENTER=1`, so a prefix has ONE session (see below).
4. `cd` into the exe's folder (games load assets relative to it), then
   `gamemoderun umu-run <exe> <arguments>`.

### One session per prefix

The umu wrapper gives every `umu-run` a private `/tmp`, and Wine keeps its server socket there, so a
second launch into a running prefix used to start a second wineserver: Battle.net never saw the
first client and opened another one (two tray icons, 12/12/2026). The sweep made it worse, because
it only matched the `<dir>` spelling: it found no wineserver and killed the first session's
supervisors.

With `UMU_CONTAINER_NSENTER=1` the first launch starts the runtime's launcher service on the session
bus (`com.steampowered.App<md5 of the prefix path>`) and a later one runs inside that container
through `steam-runtime-launch-client`. Measured on 12/12/2026 with umu 1.4.4 in a throwaway prefix:
the second launch re-entered in 0.7 s and the prefix kept one wineserver, so Battle.net's own
single-instance guard raises the open window. The price is 5 s on a cold start, the five 1 s tries
umu spends looking for a bus that is not there yet.

The `GAMEID` is only a label: GE-Proton's protonfixes have no fix for the Battle.net client, so no
umu-database id is needed.

## Window classes

Proton names EVERY window of a prefix `steam_app_<prefix>` (from `GAMEID=umu-<prefix>`), not the exe
the way plain Wine did (`hearthstone.exe`). A game started by the Battle.net client is its child,
so WoW and Hearthstone are `steam_app_battlenet` too. Consequences, all handled:

- **The bar's icon** comes from the `.desktop` entry, found by the window's TITLE, which is the
  entry's `Name` (`AppIcon` matches it after `heuristicLookup`, which knows only ids and
  `StartupWMClass`). `windowClass` still sets `StartupWMClass` for the launcher (Battle.net does).
- **Hyprland rules** tell games apart by TITLE inside that class (`rules.lua`): Hearthstone's
  `render_unfocused`, and the Gaming profile counts any titled window that is not `Battle.net*`.
- **Dialogs** open where Wine asks, which put Battle.net's on the other monitor at x=-480 and dimmed
  its own window. A floating `steam_app_*` window with a tiled sibling of the same process joins the
  sibling's workspace, centered (`rules.lua`).

## The programs and their arguments

The command lines are the ones the Bottles library used, which were taken from each game's `.lnk`
or Battle.net's config (the old Bottles note is in git history since 06/12/2026):

| Program           | Starts                                   | Arguments                                         |
| ----------------- | ---------------------------------------- | ------------------------------------------------- |
| Battle.net        | `Battle.net.exe`                         | the four Chromium flags below, `--in-process-gpu` |
| World of Warcraft | `World of Warcraft Launcher.exe` (shim)  | `--productcode=wowf` (the `_forever_` flavour)    |
| Hearthstone       | `Battle.net.exe`, not its own launcher   | `--exec=launch WTCG` plus the Chromium flags      |
| Warcraft III      | `Warcraft III Launcher.exe` (shim)       | `--productcode=w3`                                |

The Chromium flags (`--no-proxy-server`, `--disable-features=CriticalClientHint`,
`--enable-features=UserAgentClientHint`) came from the Wine era of the client and are kept as
proven, not re-measured under Proton.

## Moving Battle.net (06/12/2026)

A fresh prefix through `game-install battlenet Battle.net-Setup.exe`, a new login, then the old
bottle's `ProgramData/Battle.net/Agent/product.db` (and `.product.db`) plus the user's
`AppData/Roaming/Battle.net/Battle.net.config` copied in with the client and its Agent closed. The
product database is what lists the installed games and their folders, so with the links in place
the client finds WoW and Hearthstone without a "locate the game" round. Warcraft III was never in
it; it starts through its own shim.

## Versions and layout

- umu-launcher and GE-Proton come from `pkgs.unstable`, and Hydra's wrappers use the same umu. The GE
  build is linked unversioned at `~/.local/share/Steam/compatibilitytools.d/GE-Proton`
  (`my.games.proton`), which Hydra also reads. umu's Steam Runtime updates itself in
  `~/.local/share/umu`.
- `~/Games/prefixes` is a nested subvolume (out of the `@home` snapshots), and `~/Games` is out of
  the backup. Saves that live inside a prefix are therefore NOT backed up; a game whose saves matter
  gets a `my.games.saves` link or a mirror.
- Game folders stay on the Windows disk and are symlinked into the prefix
  ([games disk](../boot-and-storage/games-disk.md)); a prefix itself never goes on NTFS.
