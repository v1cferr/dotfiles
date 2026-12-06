# 0021. Wine games run through umu, declared, and Bottles leaves

Every Windows program outside Hydra and Steam (Battle.net and its games, plus the loose repacks)
runs through `umu-run` with the GE-Proton build Hydra and Steam already use, one prefix per
launcher or game under `~/Games/prefixes`. The repo declares the programs, their command lines and
their launcher entries; no launcher app owns that state. Bottles is removed.

- **Status**: accepted
- **Date**: 06/12/2026

## Context

Bottles held six prefixes: Battle.net (WoW, Hearthstone, Warcraft III), three repacks (Black Flag,
Victoria 3, Valheim), a Cities Skylines II copy that Hydra had already replaced, and a 688 MiB
leftover. It brought a second runner stack (its own wine-staging, DXVK and vkd3d downloads) next to
the GE-Proton that Hydra and Steam share, and its library lives in `bottle.yml` and `library.yml`,
which the app rewrites, so the repo could only insert into it through an activation script
(the Bottles note, in git history). After the jump to NixOS 26.11 a restarted tray bridge
left Battle.net's tray orphaned, which is the kind of breakage a GUI-state layer hides.

Compared on 06/12/2026, with the community's state of the art:

- **umu-launcher, declared here.** What Heroic (default since 2.16), Faugus and Hydra itself run
  underneath. No ready-made Nix recipe exists, but the repo already had every piece: umu, the GE
  link and a working wrapper (`hydra-offline`).
- **Faugus Launcher.** A light GUI on umu with a Battle.net preset, but its state is GUI state and
  it had an open "Battle.net does not install" issue.
- **Lutris.** The classic route with a community Battle.net script; heavier, GUI state again.
- **Steam, as a non-Steam game.** Already installed, but the shortcuts are binary `shortcuts.vdf`
  state and the prefix lands in `compatdata`.
- **Hydra.** It only adds games from its catalog, not a loose executable.

## Decision

**umu, declared.** `modules/home/apps/umu-games.nix` declares the prefixes (`my.games.wine.prefixes`,
with each one's environment) and the programs (`my.games.wine.apps`), and generates:

- `game <program>`: `umu-run` in the program's prefix, under `gamemoderun` with MangoHud by default,
  with the orphan sweep Bottles' launcher already had;
- `game-install <prefix> <installer.exe>`: a new prefix plus an installer run in it;
- a launcher entry per program, with the icon pulled out of its exe.

**Always latest.** umu-launcher and GE-Proton come from `pkgs.unstable` (layer 2), because the
Wine/Proton stack changes faster than a release tracks it. If unstable ever lags a release a game
needs, the next step is umu's own flake (layer 3), not a pin.

**Same layout rule.** Games stay on the Windows disk, symlinked into the prefix where the launcher
looks; prefixes stay on btrfs, never on NTFS ([games disk](../notes/boot-and-storage/games-disk.md)).

## Consequences

- One Proton stack for every Windows game on the machine: the same GE, ntsync, GameMode and
  MangoHud whether Hydra, Steam or `game` starts it.
- Moving each game is manual state work done once: a fresh prefix, Battle.net logged in again, the
  saves that lived inside Bottles copied across and checked.
- The XEmbed tray bridge (`xembedsniproxy`) stays: Wine still publishes the old tray protocol, and
  its native StatusNotifierItem support is an unmerged merge request.
- A program's settings that Bottles exposed as toggles (DXVK version, sync mode) are now Proton's
  defaults or a variable in the prefix's `env`, written in the repo.

## Amendment, same day

Once Battle.net worked through umu, the three repacks went to **Hydra** instead of umu-games: Hydra
runs any `.exe` from its library, so the rule became "Hydra holds games, umu-games holds launchers
Hydra cannot run". Each repack's executable is pinned by the Hydra sync from
`my.games.hydra.executables`, and the saves that lived inside the prefixes moved to
`~/.local/share/game-saves`, which the backup keeps, linked back with `my.games.saves`.
Black Flag Resynced had already been deleted from the Windows disk; only its saves were kept.
