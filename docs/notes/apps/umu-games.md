# umu games

`modules/home/apps/umu-games.nix`. Windows programs that are not Hydra's or Steam's run through
`umu-run` with GE-Proton, one prefix each under `~/Games/prefixes`. Why umu and not Bottles:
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

1. The orphan sweep from Bottles' launcher: clients of the prefix whose wineserver died hold a ghost
   tray icon, so they are killed when no wineserver is alive.
2. `WINEPREFIX`, `GAMEID=umu-<prefix>`, `PROTONPATH` (the GE link), quiet Wine/DXVK/vkd3d logs and a
   10 GiB Mesa shader cache, then the prefix's `env`.
3. `cd` into the exe's folder (games load assets relative to it), then
   `gamemoderun umu-run <exe> <arguments>`.

The `GAMEID` is only a label: GE-Proton's protonfixes have no fix for the Battle.net client, so no
umu-database id is needed.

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
