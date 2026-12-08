# 0022. Impermanence goes through preservation, not the impermanence module

When the root (and later the home) goes ephemeral, what survives a boot is declared with
[nix-community/preservation](https://github.com/nix-community/preservation), under
`preservation.preserveAt."/persist"`. The nix-community/impermanence module is not used.

- **Status**: accepted
- **Date**: 08/12/2026

## Context

The impermanence item in `docs/open-items.md` left the tool open: "the `impermanence` module
(nix-community) or the Foundry scheme". Foundry is not a third tool, it is a pattern built on the
impermanence module (the btrfs wipe, a `dont-wipe` marker, each service module declaring its own
state), and that pattern works the same on either tool. The wipe script itself is ours either way:
neither tool restores `@-blank` or keeps the old roots.

Compared on 08/12/2026, with preservation's source at `00be7f7` (last commit 25/10/2026):

- **nix-community/impermanence.** The mature, widely used one, with the most examples. It creates
  directories, sets ownership and sets up the bind mounts from activation scripts and bash
  services, with runtime logic that guesses what a path needs. The early-boot files are where its
  workarounds live (impermanence#254 for `/var/lib/private`).
- **nix-community/preservation.** Generates only static configuration: systemd-tmpfiles rules and
  mount units, no interpreter at activation. Its one hard requirement is the systemd initrd, which
  is already the only initrd here since NixOS 26.11. Each entry says when (`inInitrd`) and how
  (`bindmount` or `symlink`) it is set up, which is what `/etc/machine-id`, the SSH host keys, the
  sops age key and `/var/lib/sbctl` need. Its per-user entries take the same shapes as
  impermanence's, relative to the home.

## Decision

**preservation.** The requirement that makes others pass on it costs nothing here, and static
units over activation bash is the idiomatic, inspectable path: every mount shows up in
`systemctl`, nothing runs a script to guess.

The home's list in `modules/home/persistence.nix` (`my.persist`) is written in the shapes both tools
share, so it is handed to `preservation.preserveAt."/persist".users.v1cferr` as it is.

## Consequences

- Every entry is precise or it is wrong: a file or directory whose mode differs from the default
  (`0644`, `0755`) says so, and early files say `inInitrd = true`. There is no runtime logic to
  cover a gap, which is why the VM run in the plan comes before the real wipe.
- `/etc/machine-id` needs preservation's documented recipe (`inInitrd`, `how = "symlink"` and a
  `systemd-machine-id-commit` override pointing at `/persist`), not a plain entry.
- preservation is `preservation.enable`, a global switch the impermanence module does not have.
- It targets `nixos-unstable` while this repo's base is stable (26.11). An incompatibility is
  caught by `nix flake check` before anything boots; if one appears, the input is pinned, not
  dropped.
- It is younger and has fewer users, so fewer worked examples when something breaks.
