# android-iac: Android devices' posture, read over ADB

`tools/android-iac/`, installed by `modules/home/apps/android.nix`, and run by hand with the
device connected. It reads each Android device's host file as JSON and compares it with what the
device answers: [`hosts/motorola-edge-70-fusion/default.nix`](../../../hosts/motorola-edge-70-fusion/default.nix),
the phone and the default, and [`hosts/samsung-galaxy-watch8/default.nix`](../../../hosts/samsung-galaxy-watch8/default.nix),
with `--device samsung-galaxy-watch8` ([what is particular to the watch](wear-os.md)). Why it exists and what was rejected:
[ADR 0017](../../decisions/0017-android-device-management.md). How to open and close a session:
[the guide](../../guides/android-adb-session.md).

## What it can and cannot do

Android is not NixOS. A NixOS host is BUILT from its declaration, so the declaration is the
system. A phone is only OBSERVED: the declaration is a list of expectations, and most of the
system sits behind permissions the ADB shell user does not have. Without root (and root is out,
see the ADR) this tool can read build properties, SELinux, settings the shell can read, the
package lists, each app's runtime permissions, and the NFC state. It cannot read app data, an
account, the lock screen's strength, most vendor settings, or anything under `/data`.

## The architecture

| File                                                                                    | Its one job                                                                                 |
| --------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------- |
| `adb.py`                                                                                | the ONLY process call; an allowlist of read-only argv shapes checked before running         |
| `parse.py`                                                                              | adb's text output into data, tolerant of noise                                              |
| `hardware.py`                                                                           | the hardware reads (fixed argv only), each value parsed out, the sanitized report           |
| `sanitize.py`                                                                           | fail-safe redaction: allowlisted properties, identity-shaped keys dropped, a final scrubber |
| `spec.py`                                                                               | the host JSON plus the local overlay, validated                                             |
| `apps.py`, [`android-iac-seal`](../../../tools/android-iac/scripts/android-iac-seal.sh) | the phone's enabled third-party apps, sealed into sops as the overlay                       |
| `state.py`                                                                              | device selection by declared identity, the reads, the inspect report                        |
| `compare.py`                                                                            | declared against observed, one status per check                                             |
| `managed.py`, `plan.py`, `apply.py`                                                     | phase 2: the managed block, validated, the plan and its rehearsal (read-only)               |
| `write.py`                                                                              | phase 2: `apply` and `rollback`, the only writes, verified and journaled                    |
| `session.py`                                                                            | `audit`'s connect, pair and disconnect, with their own allowlist of host-side commands      |
| `doctor.py`, `cli.py`                                                                   | the commands                                                                                |

`audit` is the only command that changes anything, and only on THIS side: what the local adb
server is connected to. `connect`, `disconnect` and `pair` pass a second allowlist (an
`IPv4:port` argument and nothing else), and the pairing code travels on stdin, never in argv or
in an error. nixpkgs' `android-tools` is built without mDNS (`unknown host service 'mdns:check'`,
measured on 07/11/2026 with 35.0.2), so the port comes from `avahi-browse`, or from a prompt.

The hardware reads are fixed argv shapes too: `cat` of four named files (`/proc/cpuinfo`,
`/proc/meminfo`, the CPU range, the battery's design capacity) and of `cpuinfo_max_freq` per CPU
matched digit by digit, `df -k /data`, `wm size`, `wm density`, `uname -a`, `pm list features`,
and `dumpsys` of `battery`, `sensorservice` and `display`. A path the caller chooses is refused.

The allowlist is the safety property: `settings put`, `pm disable-user`, `pm uninstall`, `reboot`,
`su`, and an argument that could smuggle a second command into the remote shell are refused
before anything runs. The tests prove it with a fake adb that records every call.

## Several devices (01/12/2026)

Every folder under `hosts/` that is an Android device is passed to the package, which writes one
spec per device (`ANDROID_IAC_SPECS`) and keeps the phone as the default (`ANDROID_IAC_SPEC`), so
every command and the weekly timer work as before. `--device <name>` picks another one.

- **Selection by declared identity.** `adb devices -l` prints each device's model with every
  non-alphanumeric character as `_`; the declared model keeps only the matching ready devices.
  With the phone and the watch attached, `--device` alone is unambiguous; none matching is
  `no ready device is a <model>`, two is a request for `--transport-id`.
- **Pinned.** Once chosen, every read runs with `-t <transport id>`, so a device that connects
  mid-run never receives one. Only `ANDROID_SERIAL` set by hand is left to adb.
- **Identity, strictly.** Before any audit, `ro.product.manufacturer` and `ro.product.model` must
  equal the declaration; one that does not answer is refused, not passed.
- **Read-only unless managed.** A device without a `managed` block gets an Adb whose `write`
  refuses before anything runs. The watch has none.
- **One overlay per device.** The phone keeps `local.json`; any other device reads
  `<name>.local.json`, so the phone's sealed app list never applies to the watch.
- **No fixed address.** `audit --endpoint IPv4:port`, or a pick among the endpoints mDNS
  announces (endpoints only: the service names carry serials); a wrong pick is refused after
  connecting, and disconnected.

`android-iac hardware` prints identity, SoC and CPU, memory and `/data`, display, battery,
connectivity features, sensor types, the OS and the security posture; a host may declare a
`hardware` block (ABI, cores, a RAM range, display, features present and absent, sensor types) that
`diff` checks with the same statuses. Storage and battery are state: reported, never declared.

## Reading the diff

| Status        | Meaning                                                                                | What to do                                           |
| ------------- | -------------------------------------------------------------------------------------- | ---------------------------------------------------- |
| `in-sync`     | observed equals declared                                                               | nothing                                              |
| `drift`       | observed differs, with evidence                                                        | fix the phone, or change the declaration in a commit |
| `unknown`     | no evidence: the read failed, or the key is unset and its default is unreadable        | never read it as a pass                              |
| `unsupported` | the thing does not exist on this build (a package the vendor ships under another name) | fix the declaration                                  |
| `manual`      | only a person can settle it                                                            | look at the phone                                    |

Exit codes, the same for `diff` and `verify`: `0` all in sync, `1` any drift, `3` no drift but
something is unknown, manual or unsupported, `2` the environment blocks the run (no adb, no phone,
not authorized, several devices and no way to tell them apart, a broken spec).

One `manual` result is expected on every audit: the lock screen check can only prove the lock is
not "None", since a swipe answers the same. Wireless debugging stays on by choice since 08/11/2026
(the host README), so it is not declared; USB debugging is, held off.

## The weekly audit

A `--user` timer (`android-iac-weekly`, Sundays at 12:00, `Persistent`) runs `audit` with no
terminal, which is possible only because wireless debugging stays on. It never waits for a
person: a prompt (wireless debugging off, a new pairing) ends the run as an environment error.
The journal keeps every run (`journalctl --user -u android-iac-weekly`); a push (`notify`) goes
out on drift, on an `unknown` row, and after two misses in a row, since one week away from home
is normal. Run it now with `systemctl --user start android-iac-weekly`.

## Security policy

Never root, never unlock the bootloader, never touch system partitions, Verified Boot or SELinux,
never install Magisk or anything that hides from Play Integrity, never wipe, reset or debloat. The
tool cannot do any of this by construction, and phase 2's writes, when they come, are limited to
the allowlist the ADR describes.

## What never enters the repo

Serials, IMEI, MEID, the Android ID, MAC and Bluetooth addresses, SSIDs, account names, the
device name, contacts, messages, and the list of apps I use in plain text (it is sealed in sops,
see the host README). `inspect --json` carries the app list
and is personal: it goes to the terminal, never to a file in the tree. The tests use synthetic
output only.

## Phase 2: writing, designed on 07/11/2026

The ADR fixes the contract; this is the design that meets it. What ADB can write without root is
real (the shell user holds `WRITE_SECURE_SETTINGS`, and `pm` can disable packages and revoke
permissions), so phase 2 uses exactly that and nothing past it.

**Three policies per item.** `audit` (what exists: read and compare), `managed` (the tool may fix
it), `manual` (only a person can). Managed items live in their own block of the host file:

```nix
managed = {
  settings.global.stay_on_while_plugged_in = "0";
  packagesDisabled = [ "com.vendor.bloat" ]; # pm disable-user --user 0
  permissionsRevoked."org.example.app" = [ "android.permission.RECORD_AUDIO" ]; # pm revoke
};
```

The spec refuses a managed key that is also audited or manual, a value that is not a number or a
package/component name, and disabling anything in `mustBeEnabled` or in a floor written in the
code (Play Services, the Play Store, NFC, the phone, SystemUI, Settings, WebView, the permission
controller).

**A second allowlist, for writes only**: `settings put` and (for rollback) `settings delete`,
`pm disable-user --user 0` and `pm enable`, `pm revoke` and `pm grant`. Refused by construction:
`pm uninstall`, `pm clear`, `reboot`, any reset or wipe, `su`, `fastboot`. Only values the
sanitizer already lets through can be written, so the log is sanitized AND holds the exact
previous value a rollback needs.

**Four steps, never skipped:**

1. `plan` reads the phone fresh and lists only the operations where observed differs from
   declared (idempotent: an in-sync phone plans nothing). Each carries its before and after
   values, whether it is reversible and whether it is sensitive. A managed item it cannot read
   blocks the plan instead of being guessed. The plan is saved under
   `$XDG_STATE_HOME/android-iac/plans/` (mode 0600, never in the repo) with the spec's digest and
   the build fingerprint.
2. `apply --dry-run <plan>` reads again, refuses a plan the phone has moved away from, prints the
   changes one line each (`--verbose` adds each exact adb command and its undo), and marks the plan
   rehearsed.
3. `apply <plan>` requires that rehearsal, of that plan, under 10 minutes old; asks a typed
   confirmation for sensitive operations (`secure.*`, connectivity, permissions); runs one
   operation at a time, re-reads each to verify, and stops at the first failure. Every step goes
   to a JSONL journal under `$XDG_STATE_HOME/android-iac/journal/`.
4. `rollback <journal>` undoes in reverse order, but only the operations whose current value is
   still what `apply` left; one changed by hand since is skipped and reported as drift. A key that
   did not exist before is removed with `settings delete`.

What stays irreversible is simply not offered: uninstalling, clearing data, resetting. An OTA can
still reset a value or rename a key, which the next `plan` shows.

**Status**: 2a delivered on 07/11/2026: `plan` (`plan.py`, the block in `managed.py`, the write
shapes in `adb.py`) exits 0 with nothing to change, 1 with a plan saved, 3 when something is
blocked, in which case nothing is saved. `diff` shows managed items as `managed <target>`.
2b delivered the same day: `apply --dry-run [plan]` (`apply.py`, the latest plan by default)
refuses a plan whose declaration digest, build fingerprint or operations no longer match a fresh
read, rebuilds the commands from that read (never from the file), and writes the rehearsal mark
(the plan's sha256 and the time, 0600) under `rehearsals/`. Exit 0 rehearsed, 1 refused, 2 no
usable plan. `audit` runs both after the diff when the host declares a `managed` block, the
rehearsal on a second fresh read.
2c-2e delivered on 08/11/2026 (`write.py`, the only code that writes, through `Adb.write`):
`apply [plan]` needs that plan's rehearsal under 10 minutes old and still fitting a fresh read,
the word `apply` typed, and each sensitive target typed by name. It runs one operation at a time,
re-reads it, and stops at the first that fails or does not read back as declared. A write the
phone refuses (`package is non-disable`) whose re-read shows nothing moved is journaled as
`refused` and the run goes on; the end names them, to drop from the host. Every step goes
to `journal/<time>.jsonl` (0600). `rollback [journal]` undoes newest first, skips what was changed
by hand since, and journals in the same file. Settings and packages are tested on a fake phone
whose state follows the writes; permission revokes share the path but are not exercised yet.

**Delivery, one usable step per commit**: 2a `plan` (read-only); 2b `apply --dry-run`; 2c
`apply` and `rollback` for settings, starting with harmless keys; 2d packages; 2e permissions.
Each with tests on a fake phone whose state changes when it is written to.

## Future research, not a plan

A GSI, AOSP or a custom ROM (GrapheneOS does not support this phone) would make the device far
more declarative, and would also fail Play Integrity, which ends banking and NFC payments. It stays
here as research for a secondary device, never for this one.
