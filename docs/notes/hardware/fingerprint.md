# Fingerprint: the T480s reader through python-validity

`modules/nixos/hardware/fingerprint-validity.nix`, imported by `hosts/t480s/hardware.nix`. The
package is `pkgs/python-validity`.

## Why not stock fprintd

The reader is a Synaptics `06cb:009a` ("Prometheus"). libfprint 1.94.100, the one in our nixpkgs on
22/12/2026, has no driver that claims it: `fprintd` would start and list no device. Three routes
exist, and the one chosen is the most used on this model:

| Route                                   | State on 22/12/2026                                                                                           | Verdict                                                                                                    |
| --------------------------------------- | ------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------- |
| **python-validity behind open-fprintd** | Working on Ubuntu, Arch and Fedora; `open-fprintd` 0.7 is in nixpkgs, `python-validity` 0.15 (06/2025) is not | **CHOSEN.** Packaged here, without the stale NixOS flake (tested on 22.11 only)                            |
| Native libfprint driver, MR !626        | Not merged when last checked publicly (17/11/2026); packaged for Fedora and AerynOS only                      | The future: when it lands in a libfprint release, this module and the package leave for `services.fprintd` |
| A TOD driver from the community         | An Arch PKGBUILD, few users                                                                                   | Rejected: same firmware step, less tested                                                                  |

## How it fits together

- `open-fprintd` owns fprintd's D-Bus name (`net.reactivated.Fprint`), so every fprintd client and
  `pam_fprintd.so` talk to it unchanged. `services.fprintd` must stay off (an assertion holds it).
- `python3-validity.service` is the driver. It registers the sensor with open-fprintd over D-Bus.
- The clients (`fprintd-enroll`, `-verify`, `-list`, `-delete`) are nixpkgs' fprintd **binaries
  only**: its daemon and D-Bus files never reach the system, or they would fight over the name.
- **The firmware.** On its first start the driver uploads a firmware extension and pairs with the
  sensor over TLS. The file comes from Lenovo's Windows driver (`nz3gf07w.exe`), fetched at build
  time by the sha512 python-validity itself pins and extracted with innoextract, so nothing is
  downloaded at runtime. It is unfree, like the rest of Lenovo's blobs.
- **No `--debug`.** Upstream's unit starts the driver with it, and it dumps the sensor's decrypted
  TLS traffic into the journal (seen on the first start, 22/12/2026); the package drops the flag.
- **Suspend.** The first test failed (22/12/2026): the kernel warm-reset the sensor on resume, the
  driver re-opened it, and the first match crashed it with `Errno 19`; nothing started it again.
  The fix, after [arprge's Fedora packaging](https://github.com/arprge/t480-libfprint-fingerprint):
  a udev rule turns USB persist off for `06cb:009a`, so the kernel enumerates it afresh, and the
  driver follows the device (restarted on add, stopped on remove), with `Restart=always` behind
  it. `open-fprintd-suspend`/`-resume` stay as upstream ships them.
- **Why `restart` on add, and not `SYSTEMD_WANTS`.** The remove and the add arrive almost together,
  and systemd refuses a wanted start while the stop is still queued ("Transaction is destructive").
  On 25/12/2026 that left the driver dead after 1 of that boot's 3 resumes, until a rebuild started
  it. `systemctl restart` replaces the queued stop; both were reproduced on a throwaway user unit
  (27/12/2026).
- **Why `Restart=always`.** On a USB error mid-match the driver quits its loop and exits 0, which
  `on-failure` ignores. A `systemctl stop` still stops it. `RestartSec=7` stays under the driver's own
  backoff, which refuses more than 10 starts a minute and counts the refused ones too.

## First use

After the `rebuild`, as yourself:

```sh
systemctl status python3-validity   # active; its log shows the firmware upload on the first start
fprintd-enroll                      # right index by default; `-f <finger>` for another
fprintd-verify                      # must answer verify-match
```

Each person enrolls their own fingers in their own account.

## Where a finger unlocks

| Where                         | How                                                                                      |
| ----------------------------- | ---------------------------------------------------------------------------------------- |
| The QML lock (SUPER+L, idle)  | `lock/Finger.qml` on `quickshell-fprint`, beside the password; retried while locked      |
| hyprlock, the lock's fallback | its own `auth:fingerprint`, over fprintd's D-Bus                                         |
| The app vault card            | the same component, beside the login password (`my.vault.localUnlock`, desktop/vault.md) |

Not sudo, not GDM's login: a finger there would let any background process get root with a
touch (CVE-2024-37408), and the first login needs the password for the keyring anyway.

## Known limits

- **Enrolling asks for no password.** open-fprintd does no polkit check, so anyone at the keyboard
  of an open session can add a finger to THAT account. The screen lock is what guards it.
- **The first start resets the sensor.** Fingers enrolled through Windows on this laptop, if any,
  are gone.
- Fingerprint is a convenience for an unlocked machine, never the first login: LUKS and the
  keyring still need the password at boot (decision 0018).
