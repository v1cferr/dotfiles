# 0027. Flatpak comes in for Sober alone, declared through nix-flatpak

The laptop runs Roblox through Sober, a Flatpak installed in my home by the nix-flatpak module and
updated weekly. Flatpak is for an app that ships nowhere else, never an alternative to a Nix package.

- **Status**: accepted, to review by 2027-06-30, or when Sober or a rival can be packaged in Nix
- **Date**: 22/12/2026

## Context

I want to play Roblox with my sister on the t480s. Roblox has no Linux client, and its anti-cheat
has blocked Wine since 2024, so the umu route of [0021](0021-wine-games-through-umu.md) does not
apply. What works is running its Android build. Until today this repo had no Flatpak on purpose:
Stack Wallet's was rejected as "a second package system next to Nix" ([crypto](../notes/apps/crypto.md)),
but that app also had an AppImage. Sober's FAQ says it will never be distributed outside Flatpak.

## Options

Read on 22/12/2026, from each project's docs and issue tracker, not tried here:

- **Sober through nix-flatpak.** The most used client, verified on Flathub, with the desktop
  interface. Closed source, and 372 open issues.
- **Cordial.** GPL-3.0 with its own flake, so it might need no Flatpak. Rejected for now: created in
  August 2026, "Experimental" by its own README, with no window on some wlroots setups (#38).
- **Waydroid.** Rejected: a whole Android on 4 cores and 11 GiB of RAM, with the phone interface.
- **Sober in a NixOS container**, the wiki's recipe. Rejected: far more code, sudo to open the game,
  and tested by its author on an AMD GPU only.
- **A pinned Flatpak commit.** Rejected: the server moves, and an old client can stop connecting.

## Decision

`hosts/t480s/games.nix` turns on Flatpak's system half and imports
[`modules/home/apps/sober.nix`](../../modules/home/apps/sober.nix) into my home, where the app is
declared. GNOME Software, which GNOME adds as soon as Flatpak is on, stays off, so the apps have one
owner.

## Consequences

- **An exception to rule 13.** The lock pins the module, not the app: which Sober runs depends on the
  day, and a NixOS rollback does not bring the old one back.
- The first `rebuild` only starts the download; the app shows up when it finishes.
- The GNOME runtime takes about 1.1 GB in `~/.local/share/flatpak`, outside the store and its GC.
- Another Flatpak needs the same test: no Nix package, no AppImage, no tarball to repackage.
