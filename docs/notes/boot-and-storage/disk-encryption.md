# Disk encryption on the desk: the plan, not yet done

The desk NVMe has no LUKS ([0006](../../decisions/0006-no-disk-encryption.md)). This page is the
research and the chosen direction from 04/12/2026, written so the conversion can be done later
without redoing the homework. Nothing here is applied yet.

## Is it worth it on a desktop?

Yes, but it is not urgent. The usual answer "a desktop does not leave the house" covers burglary,
which is rare. It misses two things:

- **What the disk holds.** The sops age key (`/var/lib/sops-nix/key.txt`) decrypts every secret in
  the repo: the FAI VPN, tokens, the Bitwarden-sourced passwords. The SSH host keys and the sbctl
  db keys sit next to it. A disk that walks away means rotating all of it.
- **Disks leave without a thief.** An NVMe that dies goes to warranty (RMA) and cannot be wiped
  first; one day the drive is sold or thrown away. Encrypted, none of that matters.

Secure Boot does not help here: it stops booting a USB stick, not pulling the NVMe and reading it
in another machine. The cost, on the other hand, is close to zero on this machine, because the hard
parts already exist (below) and the TPM unlocks without typing anything.

## What is already in place

Checked on 04/12/2026:

| Piece                     | State                                                                                    |
| ------------------------- | ---------------------------------------------------------------------------------------- |
| Secure Boot               | ON, user mode, own keys (`/run/boot-trust.json`, [boot](boot.md))                        |
| Limine                    | 12.11.2, signed, config hash enrolled                                                    |
| TPM                       | 2.0 present (`/sys/class/tpm/tpm0`)                                                      |
| TPM sealing, already used | the keyring password, `systemd-creds --tpm2-pcrs=7` (`modules/home/desktop/keyring.nix`) |
| Login                     | LightDM autologin that starts LOCKED (`hypr/lua/autostart.lua` starts the lockscreen)    |
| A LUKS template           | t480s: `hosts/t480s/disko.nix`, ESP plain, `cryptroot` with btrfs inside                 |

The locked autologin matters: with TPM unlock, powering the machine on must not land in an open
session, and it already does not.

## The chosen design

Decided with the user on 04/12/2026: the boot stays automatic, so WoL, the return after a power
loss and Sunshine keep working.

- **LUKS2 on `nvme0n1p2`**, the btrfs partition; the 1G ESP stays plain, as on t480s. The swapfile
  lives in `@swap`, so it ends up encrypted too.
- **systemd initrd**, which `systemd-cryptenroll` needs. Since 26.11 it is the only initrd NixOS
  has, so there is nothing to turn on (`boot.initrd.systemd.enable` is gone).
- **TPM2 bound to PCR 7 and PCR 15**:
  - PCR 7 is the Secure Boot state and the keys that authorized the boot. It only means
    something because Secure Boot is enforced with our own keys: a disk booted any other way
    measures a different PCR 7 and the TPM refuses.
  - PCR 15 closes the filesystem confusion attack ([oddlama, 2025](https://oddlama.org/blog/bypassing-disk-encryption-with-tpm2-unlock/)):
    an attacker swaps the encrypted partition for a fake one, the initrd unseals the real key,
    boots the attacker's root and asks the TPM again. With `tpm2-measure-pcr=yes` the initrd
    extends PCR 15 with the volume key after unlocking, so the key is sealed to PCR 15 = zero
    and nothing after the unlock can unseal it again
    ([NixOS discourse](https://discourse.nixos.org/t/a-modern-and-secure-desktop-setup/41154/17),
    [Fedora ticket](https://forge.fedoraproject.org/security/tickets/issues/7)).
  - Limine's PCR 8 and 9 (config and kernels) stay out: they change on every generation, so
    every rebuild would ask for the recovery key.
- **Slots**: TPM2 for every day, a recovery key (`systemd-cryptenroll --recovery-key`) kept in
  Bitwarden, and a passphrase for emergencies.

In Nix terms, roughly:

```nix
boot.initrd.luks.devices.cryptroot = {
  device = "/dev/disk/by-partlabel/...";
  allowDiscards = true;
  crypttabExtraOpts = [ "tpm2-device=auto" "tpm2-measure-pcr=yes" ];
};
```

and the enrollment, once, after the first boot with LUKS:

```sh
systemd-cryptenroll --tpm2-device=auto \
  --tpm2-pcrs=7+15:sha256=0000000000000000000000000000000000000000000000000000000000000000 \
  /dev/nvme0n1p2
```

## How to convert, when the day comes

Two ways, not chosen yet:

1. **In place (recommended).** From a NixOS live USB, with a fresh backup first ([restic](restic.md)):
   shrink the btrfs by 32 MiB (`btrfs filesystem resize -32m`), then
   `cryptsetup reencrypt --encrypt --type luks2 --reduce-device-size 32M /dev/nvme0n1p2`
   ([man page](https://man7.org/linux/man-pages/man8/cryptsetup-reencrypt.8.html)). The whole
   partition is encrypted in place, about an hour of downtime, and a power cut in the middle is
   resumable. `/var/lib` is never copied, which avoids the class of damage the Kingston cutover
   caused (Docker, Postgres and Sunshine broke silently).
2. **Reinstall with disko** (the t480s way, `nixos-anywhere --disk-encryption-keys`) and restore.
   Cleaner, but hours long and exactly that cutover risk.

**Rehearse first.** `hosts/ex-b560m-v5/vm-disko.nix` and `flake/vm-limine.nix` already boot this
layout and Limine with Secure Boot under OVMF. Adding swtpm and a LUKS layer there proves the TPM
unlock, the recovery key and the PCR 15 binding before the NVMe is touched.

## What it costs to live with

- **Firmware updates.** A BIOS update or a change to the Secure Boot keys changes PCR 7. That boot
  asks for the recovery key once, then the TPM slot is enrolled again
  (`systemd-cryptenroll --wipe-slot=tpm2 ...` and the command above). It is the same chore as
  `keyring-tpm-seal`.
- **Performance:** negligible on a CPU with AES-NI.
- **Limits:** a running, unlocked machine is not protected by this, only a powered-off or pulled
  disk. The session and the lock screen remain the boundary while it runs.

## Out of scope

- The SanDisk (Windows and the games, NTFS): BitLocker is its own question, see
  [games-disk](games-disk.md).
- The Seagate backup disk: [0011](../../decisions/0011-local-disk-backup.md).

## Sources

- [cryptsetup-reencrypt(8)](https://man7.org/linux/man-pages/man8/cryptsetup-reencrypt.8.html)
- [systemd-cryptenroll, ArchWiki](https://wiki.archlinux.org/title/Systemd-cryptenroll)
- [Bypassing disk encryption on systems with automatic TPM2 unlock](https://oddlama.org/blog/bypassing-disk-encryption-with-tpm2-unlock/)
- [A modern and secure desktop setup, NixOS discourse](https://discourse.nixos.org/t/a-modern-and-secure-desktop-setup/41154/17)
- [systemd TPM2 PCR measurements](https://systemd.io/TPM2_PCR_MEASUREMENTS/)
- [Limine, NixOS wiki](https://wiki.nixos.org/wiki/Limine)
