# Arch Linux legacy

A CLOSED chapter. It stays here because the archive still exists, and a repo nobody knows
how to open is worse than a repo that was deleted. This page is about the DATA;
what the old CONFIG still holds that this branch does not is measured in
[arch-parity-audit.md](arch-parity-audit.md).

> These are my legacy Arch Linux configs, which we are migrating entirely to Nix and NixOS
> so that everything is declarative instead of manual, and so that it works on any hardware
> later on.

Closed on 05/08/2026. The Kingston was formatted (01/08), the module that created the
backups was deleted, the manual `~/BACKUP-KINGSTON` copy was deleted and the local leg
(Seagate) went away. What is left is **the offsite copy only**, which passed
`check --read-data` (189 packs, 0 errors).

This pointer survives because a repo nobody knows how to open is worse than a repo that was
deleted:

The folder on the Drive was renamed from `KINGSTON` to **`ARCH-KINGSTON`** on 05/08/2026
(the old name did not say it was the Arch one).

**Where it lives now.** The NVMe copy (`~/Archive/restic-arch-kingston`, 23.67 GiB) and its
permanent `/mnt/arch-antigo` mount were deleted on 04/12/2026, unused. What remains is the copy
inside the backup repo on the Seagate, put there with `restic copy` and tagged `archive`, which
`--keep-tag archive` (`modules/nixos/services/restic.nix`) never prunes. To browse it, mount the
backup repo with `backup-browse` and open `/mnt/backup/tags/archive`.

Turn **previews** (thumbnails) off in Dolphin before browsing in there: a preview reads the
CONTENT, and on a restic mount every read decrypts and fetches packs.

The Arch dotfiles are at `modules/home/v1cferr/dotfiles` inside the snapshot (44.6 GiB). The
archive's own password left the Nix tree on 04/12/2026 and stays in Bitwarden as "Restic Arch
Kingston": the copy inside the backup repo opens with `restic_password`, and only the old
`ARCH-KINGSTON` folder on the Drive, if it is still there, needs the original one.

- Repo on GitHub: <https://github.com/v1cferr/dotfiles>
