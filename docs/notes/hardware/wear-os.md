# Wear OS: the watch as a managed, read-only device

The Galaxy Watch8 ([`hosts/samsung-galaxy-watch8/`](../../../hosts/samsung-galaxy-watch8/README.md))
is audited by the same tool as the phone, [android-iac](android-iac.md), under the same decision,
[ADR 0017](../../decisions/0017-android-device-management.md). This page is what is particular to a
watch: what ADB can see on Wear OS, how notifications reach it, and what is left for later.

## The management architecture

| Layer               | What holds it                                                     | What it guarantees                                   |
| ------------------- | ----------------------------------------------------------------- | ---------------------------------------------------- |
| Desired state       | `hosts/samsung-galaxy-watch8/default.nix`, plain data             | identity, posture and expected hardware, versioned   |
| Observation         | `android-iac --device samsung-galaxy-watch8`, read-only over ADB  | every read passes the allowlist before it runs       |
| Comparison          | `diff` and `verify`, the five statuses                            | no evidence is `unknown`, never `in-sync`            |
| Change              | none: the host has no `managed` block                             | `Adb.write` refuses before running anything          |
| Private state       | nothing yet; a `samsung-galaxy-watch8.local.json` overlay if ever | the phone's sealed app list never crosses over       |

The watch is OBSERVED, not built. A drift is fixed on the watch by hand, or the declaration
changes in a commit; the tool never pushes a value to it.

## Wireless ADB, the watch's way

The session is the phone's ([guide](../../guides/android-adb-session.md)) with three differences,
each measured on 01/12/2026:

1. **ADB debugging stays on.** On Wear OS it is the switch that wireless debugging hangs from, so
   the host does not hold `adb_enabled` off as the phone's does.
2. **No fixed address.** There is no DHCP reservation for it. `audit` takes `--endpoint IPv4:port`,
   or lists the IPv4 endpoints mDNS announces for `_adb-tls-connect._tcp` and asks which one is the
   watch. The service names carry each device's serial, so only endpoints are printed. A wrong pick
   is refused after `connect` (the model is checked against `adb devices -l`, then against
   `ro.product.model`) and disconnected.
3. **WiFi comes and goes.** The mDNS record was present, gone and back within minutes; the likely
   cause (reasoned, not measured) is Wear OS turning WiFi off while the phone is in Bluetooth range,
   and the debugging port with it. The port
   answering TCP while `adb connect` fails means the computer is not paired yet, which
   `adb pair <ip>:<pairing port> <code>` from the watch's Pair new device screen settles once.

With both devices attached, `--device` alone is enough: the declared model selects the watch,
and every read is pinned to its transport id.

## What ADB can and cannot see on the watch

| Area           | Readable without root                                                | Not readable, so never declared                          |
| -------------- | -------------------------------------------------------------------- | -------------------------------------------------------- |
| Identity       | manufacturer, model, product, codename, fingerprint, platform        | the serial is readable but never leaves the tool         |
| Processor      | SoC vendor and model, ABIs, cores, CPU parts, max frequency per core | the marketing name (Exynos W1000) and the process node   |
| Memory         | `MemTotal`, `MemAvailable`, `/data` size and use                     | the nominal capacity: the kernel keeps a share           |
| Display        | physical size, density, listed refresh modes                         | the panel type and its diagonal                          |
| Battery        | level, status, health, temperature, voltage, technology              | the design capacity: the sysfs file is closed to `shell` |
| Connectivity   | the declared features (Bluetooth, WiFi, NFC, GPS, telephony)         | the Bluetooth version, WiFi bands, GPS frequencies       |
| Sensors        | the type of every listed sensor                                      | readings: they are dropped, see Privacy                  |
| OS             | Android version and API, kernel, patch, Wear and One UI version keys | a documented mapping from those keys to marketing names  |
| Security       | verified boot, bootloader lock, vbmeta, SELinux, build type, tags    | a hidden `su`: no root indicator is no proof of no root  |

The Wear OS and One UI keys (`ro.cw_build.*`, `ro.build.version.oneui`) are FOUND by pattern in
`getprop`, not hard-coded, since Samsung documents neither.

## Privacy

`dumpsys sensorservice` carries the recent events of every sensor, heart rate included, and
`/proc/cpuinfo`, `uname -a` and `dumpsys display` carry a serial, a host name and a display id.
None of it is printed: `hardware.py` parses the one value it needs out of each output, the report
goes through the final scrubber, and the tests run the watch commands over synthetic dumps that
hold each of these, asserting none reaches stdout. Health data, location and the app list are out
of scope, by construction and by declaration.

## ntfy on the wrist

There is no ntfy client on the watch, on purpose. The path is the existing one:

```text
a service or timer --notify--> ntfy.sh --> ntfy on the phone --> Galaxy Wearable bridge --> watch
```

[`notify`](../repo/shell.md) publishes JSON to ntfy.sh with the topic from
`/run/secrets/ntfy_topic`; the phone's ntfy app holds the one subscription; Galaxy Wearable mirrors
its notifications over Bluetooth. The watch keeps no connection of its own, which is what its
battery wants.

**To enable it, once, on the phone:** subscribe the ntfy app to the topic (server `ntfy.sh`, the
name in `/run/secrets/ntfy_topic`, read in a local terminal and never pasted into a chat or a
note); the clean install of November 2026 lost that subscription silently, and nothing reached
the phone until it was redone on 01/12/2026. Then Galaxy Wearable, Watch settings, Notifications,
and turn on ntfy in the app list (it may only be listed once ntfy has shown a notification). The same screen decides WHEN the phone forwards (for instance only while its
own screen is off); the menu names are One UI's and move between versions, so the first test is
what confirms the path.

**A harmless test:**

```sh
notify -p high -T watch "watch bridge" "test from the desk, nothing to do"
```

**Action buttons.** ntfy supports up to three per message (the "Action buttons" section of
[publishing](https://docs.ntfy.sh/publish/)). A `view` action opens a URL on the phone and is the
only kind tested here; it runs nothing. `notify` does not take actions, so the test is a direct
publish with the same secret:

```sh
jq -n --arg t "$(tr -d '[:space:]' </run/secrets/ntfy_topic)" '{topic: $t, title: "watch actions",
  message: "a view button, harmless", actions: [{action: "view", label: "Open docs",
  url: "https://dotfiles.v1cferr.dev/"}]}' | curl -sf -H 'Content-Type: application/json' -d @- https://ntfy.sh >/dev/null
```

What the watch does with the button is a bridge behavior, recorded here after each test.
**01/12/2026:** the first round reached ntfy.sh and the phone, NOT the watch, which was on its
charger. The retry, off the charger with Do Not Disturb off (`zen_mode=0`, read over ADB), reached
the watch, and its "Open docs" button opened the page ON THE PHONE: a `view` action runs where the
subscription lives. Whether the charger or a first notification (Galaxy Wearable lists an app only
after one) blocked the first round was not isolated.

**What never goes through it:** ntfy.sh is a public server and the topic name is the only
password; a message is not end-to-end encrypted. So no secrets, codes, addresses or health data
in a notification, ever.

**Interactive actions, built for one use.** An `http` action makes the PHONE send a request,
which turns a notification into a remote control. The checklist: authentication of the request,
authorization per action, a short expiry, a one-time nonce against replay, an idempotent endpoint,
and an audit log on the desk. No action may be financial, administrative or destructive.

The first and only one is the app vault's "Approve on the watch"
([vault](../desktop/vault.md#approve-on-the-watch-03122026)), and it meets the list this way: one
action (release the vault apps on the card), 60 s expiry, a 128-bit nonce that dies with the
prompt, no endpoint at all (the desk streams the topic, so nothing idempotent to guard), and
`journalctl --user -t vault-approve` as the audit. The gap it accepts: authentication is the topic
plus the nonce, both visible on the public server, which is fine for a speed bump and nothing more.

**The round trip, proven on 01/12/2026.** One `http` action that does nothing but answer: its
button makes the phone POST `ack <nonce>` back to the same topic (`X-Priority: 1`, so the answer
does not buzz), and the desk reads the topic's history (`/json?poll=1&since=<sent>`) for it. Tapped
on the watch, the notification cleared itself and exactly ONE ack arrived, 12 s after the send
(the tap included), carrying the nonce that was sent. So a tap on the wrist reaches the phone as
one HTTP request that can be matched to its prompt. Nothing on the desk acts on an ack: that is
the part the requirements above still guard.

## Home Assistant: the boundary

[home-automation](https://github.com/v1cferr/home-automation) owns Home Assistant, MQTT, the IoT
devices and any control on the wrist (the Companion app's tiles and complications). This repo
owns the watch's inventory and posture, the ADB tooling, and the notification path above. The
points where they meet, documented here and built there:

- Home Assistant can publish to the same ntfy path, so one bridge serves both.
- A future watch app that talks to Home Assistant authenticates to Home Assistant, never through
  this repo's secrets.
- The watch's identity (`hosts/samsung-galaxy-watch8/default.nix`) is the one place both repos
  read it from, if they ever need to.

## Native development, later

A watch app (Kotlin, Compose for Wear OS, Tiles, the Data Layer, Health Services) gets its own
repository, and its toolchain lives in THAT repository's `devShell` (entered by direnv, as
[this repo's own](../repo/flake.md#the-devshell) is), not on this desk's global PATH: the Android
SDK from nixpkgs' `androidenv.composeAndroidPackages` (unfree, with
`android_sdk.accept_license`), a JDK, Gradle and Kotlin, pinned by its own lock. Deploying to the
watch reuses this pairing. Nothing of it is installed now, since there is no project yet.

## Troubleshooting

| Symptom                                       | Cause and fix                                                                      |
| --------------------------------------------- | ---------------------------------------------------------------------------------- |
| no endpoint in mDNS                           | the watch's WiFi is off: wake it, or set WiFi on in its settings                   |
| the port answers but `adb connect` fails      | not paired with this computer: Pair new device on the watch, then `adb pair`       |
| `no ready device is a SM-L330`                | another device is attached and the watch is not: connect the watch                 |
| `cannot prove this is samsung-galaxy-watch8`  | `getprop` did not answer: the session dropped, reconnect                           |
| `nfc` drifts to `off`                         | NFC was turned off on the watch (Settings, Connections, NFC): payments need it     |
| `nfc` is `manual`, "on power"                 | the watch turns NFC off on its charger (seen 01/12/2026): read it again off it     |
| a check reads `unknown`                       | that read failed or is closed to `shell`: never a pass, look at the watch          |

## References

- [Android Debug Bridge](https://developer.android.com/tools/adb), wireless pairing included.
- [Debug a Wear OS app](https://developer.android.com/training/wearables/get-started/debugging).
- [Notifications on Wear OS](https://developer.android.com/training/wearables/notifications), the bridging.
- [Compose for Wear OS](https://developer.android.com/training/wearables/compose) and
  [Tiles](https://developer.android.com/training/wearables/tiles).
- [Health Services](https://developer.android.com/health-and-fitness/guides/health-services).
- [ntfy: publishing](https://docs.ntfy.sh/publish/) and [the phone app](https://docs.ntfy.sh/subscribe/phone/).
- [nixpkgs: Android](https://nixos.org/manual/nixpkgs/stable/#android), `androidenv`.
