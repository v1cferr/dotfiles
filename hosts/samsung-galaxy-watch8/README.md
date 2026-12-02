# Watch: a Samsung Galaxy Watch8 (stock Wear OS)

My watch, the 44 mm Bluetooth model (SM-L330, no LTE), paired with the
[phone](../motorola-edge-70-fusion/). It pays by NFC, carries notifications and reads health
sensors, so it is held to the phone's rule: stock firmware, the bootloader LOCKED, no root, and
nothing written to it over ADB. Nix does not run on it, so this folder is DATA.

[`default.nix`](default.nix) holds its identity, its expected hardware and its desired POSTURE.
`android-iac --device samsung-galaxy-watch8` reads it as JSON and compares it with what the watch
answers, read-only: the design is [the note](../../docs/notes/hardware/android-iac.md), what is
particular to a watch (ntfy, Home Assistant, troubleshooting) [its own](../../docs/notes/hardware/wear-os.md), the decision
[ADR 0017](../../docs/decisions/0017-android-device-management.md).

## Usage

```sh
android-iac --device samsung-galaxy-watch8 audit     # connect (pick it from mDNS, or --endpoint), doctor, inspect, hardware, diff, disconnect
android-iac --device samsung-galaxy-watch8 doctor    # adb, the selection, the identity, what can be read
android-iac --device samsung-galaxy-watch8 hardware  # the sanitized hardware, OS and security report; --json
android-iac --device samsung-galaxy-watch8 diff      # every declared check; exit 1 on drift, 3 on missing evidence
```

There is no `plan` or `apply` for it: the host declares no `managed` block, so the tool's writes
are refused before they run. With the phone attached too, the declared model picks the watch.

## Expected and observed

The manufacturer's figures are expectations; the right column is what the first audit READ. Only
what ADB proves is declared as a check; the rest is recorded here, dated.

| Property      | Manufacturer (expected)                                 | Observed over ADB, 01/12/2026                                                                                                                |
| ------------- | ------------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------- |
| Model         | SM-L330, 44 mm Bluetooth                                | `SM-L330` (`samsung`), codename `fresh8bl`                                                                                                   |
| SoC           | Exynos W1000, 3 nm, 5 cores                             | `s5e5535` (`Samsung`), platform `erd5535`, 5 cores; max 4 x 1500 and 1 x 1600 MHz; CPU parts `0xd05` (Cortex-A55) and `0xd41` (Cortex-A78)   |
| Userspace ABI | not published                                           | `armeabi-v7a` only: a 32-bit userspace (`armv8l`) on a 64-bit SoC                                                                            |
| RAM           | 2 GB                                                    | `MemTotal` 1848 MiB                                                                                                                          |
| Storage       | 32 GB                                                   | `/data` 21.27 GiB (the system partitions take the rest)                                                                                      |
| Display       | 1.47", 480 x 480, Super AMOLED                          | 480x480 physical, density 340, one 60 Hz mode listed                                                                                         |
| Battery       | 435 mAh typical                                         | design capacity NOT exposed to the shell; level, voltage and temperature are                                                                 |
| Connectivity  | BT 5.3, WiFi 2.4/5 GHz, NFC, dual-frequency GPS, no LTE | bluetooth, bluetooth_le, wifi, location.gps, nfc.any/hce/ese (no plain `nfc`), no telephony                                                  |
| Sensors       | not itemized                                            | 41 types: accelerometer, gyroscope, heart rate, barometer, magnetometer, light among them, plus Samsung's ECG, BIA, EDA and skin temperature |
| OS            | Wear OS 6, One UI 8 Watch, from the factory             | Android 17 (API 37), `ro.cw_build.wear_sdk.version=7`, `ro.build.version.oneui=90000`, kernel 6.6.127, patch 2026-10-05                      |

What it showed that the box did not: the userspace is 32-bit, NFC is declared as `nfc.any`
rather than `android.hardware.nfc`, and the watch had already updated past its factory Wear OS 6
to an Android 17 base. Reading `90000` as One UI 9 Watch follows the phone's `80000` for One UI 8;
that mapping is REASONED, not documented by Samsung. The Bluetooth version, the WiFi bands and the
GPS frequencies are not readable without root and stay unverified.

## The lock screen

The watch has a PIN, confirmed by eye on 01/12/2026. `diff` keeps reporting the lock screen as
`manual`, and that is correct: over ADB a swipe lock answers the same as a PIN, so the tool can
only prove the lock is not "None".

## ADB debugging stays on

Unlike the phone, where USB debugging is held off, Wear OS gates wireless debugging behind
**ADB debugging** itself, so `adb_enabled` is not declared. The trade-off is the phone's: a paired
computer holds a full shell on the watch, so the authorizations of a computer that is no longer
mine get revoked (Developer options). The watch has no DHCP reservation, so `audit` asks which of
the endpoints mDNS announces is the watch (or takes `--endpoint`) and proves the identity
(`ro.product.model` = `SM-L330`) before reading anything else.

WiFi is the catch: Wear OS turns it off while the phone is in Bluetooth range, and with it the
debugging port. Waking the watch, or setting WiFi on in its settings, brings it back.

## What is NOT here

The serial (it is also in the mDNS service name, which the tool never prints), the MAC and
Bluetooth addresses, the LAN address, the pairing code, my apps, and anything a sensor measured.
`dumpsys sensorservice` lists recent sensor events, heart rate among them: the tool keeps only
the sensor TYPES, and its tests prove the readings never reach a report.
