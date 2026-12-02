"""What the hardware answers, read-only and without root. Each value is PARSED out of its command,
so raw output (serials in cpuinfo, sensor events, a hostname in uname) never reaches a report."""

from __future__ import annotations

import datetime as dt
import re
from dataclasses import dataclass, field
from typing import Any, Optional

import sanitize
from adb import Adb

# The features the connectivity section names; absent from `pm list features` means not declared.
CONNECTIVITY = {
    "bluetooth": "android.hardware.bluetooth", "bluetoothLe": "android.hardware.bluetooth_le",
    "wifi": "android.hardware.wifi", "nfc": "android.hardware.nfc",
    "nfcHce": "android.hardware.nfc.hce", "gps": "android.hardware.location.gps",
    "telephony": "android.hardware.telephony", "uwb": "android.hardware.uwb",
}
BATTERY_STATUS = {"1": "unknown", "2": "charging", "3": "discharging", "4": "not charging", "5": "full"}
BATTERY_HEALTH = {"1": "unknown", "2": "good", "3": "overheat", "4": "dead", "5": "over voltage",
                  "6": "failure", "7": "cold"}
# Wear OS and One UI version properties have no documented name, so they are FOUND, not guessed.
VERSION_PROP = re.compile(r"^ro\.(cw_build\.[\w.]+|build\.version\.(oneui|sem\w*)|wear\w*\.[\w.]+)$")
VERSION_VALUE = re.compile(r"^[\w.+-]{1,40}$")
SENSOR_TYPE = re.compile(r"\|\s*type:\s*([A-Za-z][\w.]*)\(\d+\)")
FPS = re.compile(r"\bfps=(\d+(?:\.\d+)?)")
MEM = re.compile(r"^(MemTotal|MemAvailable):\s+(\d+)\s+kB", re.MULTILINE)
SIZE = re.compile(r"^(Physical|Override) (size|density):\s*(\d+)(?:x(\d+))?\s*$", re.MULTILINE)
KEY_VALUE = re.compile(r"^\s*([A-Za-z][A-Za-z ]*):\s*(\S.*?)\s*$")
ARCHES = ("aarch64", "armv8l", "armv7l", "x86_64", "i686")


@dataclass
class Hardware:
    cpu_possible: Optional[int] = None
    cpu_processors: Optional[int] = None
    cpu_parts: list[str] = field(default_factory=list)
    cpu_max_mhz: list[int] = field(default_factory=list)
    mem_total_kib: Optional[int] = None
    mem_available_kib: Optional[int] = None
    data_kib: Optional[tuple[int, int, int]] = None  # size, used, available
    kernel: Optional[str] = None
    arch: Optional[str] = None
    display: dict[str, int] = field(default_factory=dict)  # physicalWidth, physicalDensity, ...
    refresh_hz: list[int] = field(default_factory=list)
    battery: dict[str, Any] = field(default_factory=dict)
    features: Optional[set[str]] = None
    sensors: Optional[list[str]] = None
    selinux: Optional[str] = None
    developer_options: Optional[str] = None
    adb_wifi: Optional[str] = None


def cpu_range(text: Optional[str]) -> Optional[int]:
    """`0-4` or `0-3,4-7` into a count; None when unreadable."""
    total = 0
    for part in (text or "").strip().split(","):
        lo, _, hi = part.partition("-")
        if not lo.isdigit() or (hi and not hi.isdigit()):
            return None
        total += (int(hi) - int(lo) + 1) if hi else 1
    return total or None


def cpuinfo(text: Optional[str]) -> tuple[Optional[int], list[str]]:
    """The processor count and the distinct `CPU part` codes; nothing else leaves (some ARM
    kernels print a `Serial` line here)."""
    if text is None:
        return None, []
    lines = [line.split(":", 1) for line in text.splitlines() if ":" in line]
    procs = sum(1 for k, _ in lines if k.strip() == "processor")
    parts = sorted({v.strip() for k, v in lines if k.strip() == "CPU part" and re.match(r"^0x[0-9a-f]+$", v.strip())})
    return procs or None, parts


def meminfo(text: Optional[str]) -> dict[str, int]:
    return {m.group(1): int(m.group(2)) for m in MEM.finditer(text or "")}


def df(text: Optional[str]) -> Optional[tuple[int, int, int]]:
    rows = [line.split() for line in (text or "").splitlines()[1:] if line.split()]
    if not rows or len(rows[-1]) < 4 or not all(f.isdigit() for f in rows[-1][1:4]):
        return None
    size, used, avail = (int(f) for f in rows[-1][1:4])
    return size, used, avail


def uname(text: Optional[str]) -> tuple[Optional[str], Optional[str]]:
    """The kernel release and the machine; the node name (field 2) is dropped."""
    f = (text or "").split()
    if len(f) < 3 or f[0] != "Linux":
        return None, None
    return f[2], next((a for a in f[3:] if a in ARCHES), None)


def wm(size: Optional[str], density: Optional[str]) -> dict[str, int]:
    out: dict[str, int] = {}
    for m in SIZE.finditer(f"{size or ''}\n{density or ''}"):
        kind = m.group(1).lower()
        if m.group(2) == "size" and m.group(4):
            out[f"{kind}Width"], out[f"{kind}Height"] = int(m.group(3)), int(m.group(4))
        elif m.group(2) == "density":
            out[f"{kind}Density"] = int(m.group(3))
    return out


def refresh(text: Optional[str]) -> list[int]:
    return sorted({round(float(m.group(1))) for m in FPS.finditer(text or "")})


def battery(text: Optional[str]) -> dict[str, Any]:
    """The first value of each known key; vendor blocks after it repeat some of them."""
    raw: dict[str, str] = {}
    for line in (text or "").splitlines():
        m = KEY_VALUE.match(line)
        if m and m.group(1).strip() not in raw:
            raw[m.group(1).strip()] = m.group(2)

    def num(key: str) -> Optional[int]:
        v = raw.get(key, "")
        return int(v) if re.match(r"^-?\d{1,9}$", v) else None

    plugged = [k.split()[0] for k in ("AC powered", "USB powered", "Wireless powered", "Dock powered")
               if raw.get(k) == "true"]
    temp, volt = num("temperature"), num("voltage")
    out: dict[str, Any] = {
        "level": num("level"), "scale": num("scale"),
        "status": BATTERY_STATUS.get(raw.get("status", ""), raw.get("status")),
        "health": BATTERY_HEALTH.get(raw.get("health", ""), raw.get("health")),
        "temperatureC": None if temp is None else temp / 10,
        "voltageMv": volt, "technology": raw.get("technology"),
        "plugged": (plugged or ["none"]) if any(k.endswith("powered") for k in raw) else None,
    }
    return out if any(v is not None for v in out.values()) else {}


def features(text: Optional[str]) -> Optional[set[str]]:
    if text is None:
        return None
    return {line.strip()[len("feature:"):] for line in text.splitlines()
            if line.strip().startswith("feature:") and "=" not in line}


def sensors(text: Optional[str]) -> Optional[list[str]]:
    """The TYPE of each listed sensor. The dump's recent events (heart rate readings among them)
    are never matched: only the list's `| type: x(n)` columns are."""
    if text is None:
        return None
    return sorted({m.group(1) for m in SENSOR_TYPE.finditer(text)})


def _int(text: Optional[str]) -> Optional[int]:
    v = (text or "").strip()
    return int(v) if v.isdigit() else None


def read(adb: Adb, props: dict[str, str]) -> Hardware:
    h = Hardware()
    h.cpu_possible = cpu_range(adb.try_call("shell", "cat", "/sys/devices/system/cpu/possible"))
    h.cpu_processors, h.cpu_parts = cpuinfo(adb.try_call("shell", "cat", "/proc/cpuinfo"))
    for cpu in range(h.cpu_possible or 0):
        khz = _int(adb.try_call("shell", "cat", f"/sys/devices/system/cpu/cpu{cpu}/cpufreq/cpuinfo_max_freq"))
        if khz is not None:
            h.cpu_max_mhz.append(khz // 1000)
    mem = meminfo(adb.try_call("shell", "cat", "/proc/meminfo"))
    h.mem_total_kib, h.mem_available_kib = mem.get("MemTotal"), mem.get("MemAvailable")
    h.data_kib = df(adb.try_call("shell", "df", "-k", "/data"))
    h.kernel, h.arch = uname(adb.try_call("shell", "uname", "-a"))
    h.display = wm(adb.try_call("shell", "wm", "size"), adb.try_call("shell", "wm", "density"))
    h.refresh_hz = refresh(adb.try_call("shell", "dumpsys", "display"))
    h.battery = battery(adb.try_call("shell", "dumpsys", "battery"))
    design = _int(adb.try_call("shell", "cat", "/sys/class/power_supply/battery/charge_full_design"))
    if design is not None:
        h.battery["designCapacityMah"] = design // 1000  # the kernel reports µAh
    h.features = features(adb.try_call("shell", "pm", "list", "features"))
    h.sensors = sensors(adb.try_call("shell", "dumpsys", "sensorservice"))
    h.selinux = (adb.try_call("shell", "getenforce") or "").strip() or None
    for attr, key in (("developer_options", "development_settings_enabled"), ("adb_wifi", "adb_wifi_enabled")):
        v = (adb.try_call("shell", "settings", "get", "global", key) or "").strip()
        setattr(h, attr, None if v in ("", "null") else v)
    return h


def form_factor(h: Hardware, props: dict[str, str]) -> Optional[str]:
    if h.features is not None and "android.hardware.type.watch" in h.features:
        return "watch"
    chars = props.get("ro.build.characteristics")
    return chars.split(",")[0] if chars else None


def root_indicators(props: dict[str, str], selinux: Optional[str]) -> list[str]:
    """What points at root or an unlocked device. An empty list is NOT proof of no root: an
    unprivileged shell cannot see a hidden su."""
    checks = (("ro.debuggable", "0"), ("ro.secure", "1"), ("ro.build.type", "user"),
              ("ro.build.tags", "release-keys"), ("ro.boot.verifiedbootstate", "green"),
              ("ro.boot.flash.locked", "1"))
    out = [f"{k}={props[k]}" for k, want in checks if k in props and props[k] != want]
    if selinux is not None and selinux != "Enforcing":
        out.append(f"selinux={selinux}")
    return out


def _gib(kib: Optional[int]) -> Optional[float]:
    return None if kib is None else round(kib / 1024 / 1024, 2)


def report(h: Hardware, props: dict[str, str], today: Optional[dt.date] = None) -> dict[str, Any]:
    p = props.get
    patch = p("ro.build.version.security_patch")
    try:
        age: Optional[int] = ((today or dt.date.today()) - dt.date.fromisoformat(patch or "")).days
    except ValueError:
        age = None
    feats = h.features
    data = {
        "identity": {"manufacturer": p("ro.product.manufacturer"), "model": p("ro.product.model"),
                     "product": p("ro.product.name"), "codename": p("ro.product.device"),
                     "fingerprint": p("ro.build.fingerprint"),
                     "platform": p("ro.board.platform") or p("ro.hardware"),
                     "formFactor": form_factor(h, props)},
        "processor": {"socManufacturer": p("ro.soc.manufacturer"), "socModel": p("ro.soc.model"),
                      "abi": p("ro.product.cpu.abi"), "abis": [a for a in (p("ro.product.cpu.abilist") or "").split(",") if a] or None,
                      "arch": h.arch, "cores": h.cpu_possible, "onlineProcessors": h.cpu_processors,
                      "cpuParts": h.cpu_parts, "maxMhzPerCore": h.cpu_max_mhz},
        "memory": {"totalMiB": None if h.mem_total_kib is None else h.mem_total_kib // 1024,
                   "availableMiB": None if h.mem_available_kib is None else h.mem_available_kib // 1024,
                   "dataGiB": None if h.data_kib is None else {
                       "size": _gib(h.data_kib[0]), "used": _gib(h.data_kib[1]), "available": _gib(h.data_kib[2])}},
        "display": {**h.display, "refreshHz": h.refresh_hz},
        "battery": h.battery,
        "connectivity": {k: None if feats is None else v in feats for k, v in CONNECTIVITY.items()},
        "sensors": h.sensors,
        "os": {"android": p("ro.build.version.release"), "api": p("ro.build.version.sdk"),
               "kernel": h.kernel, "securityPatch": patch, "patchAgeDays": age,
               "buildId": p("ro.build.id"), "incremental": p("ro.build.version.incremental"),
               "versionProps": {k: v for k, v in sorted(props.items())
                                if VERSION_PROP.match(k) and VERSION_VALUE.match(v)}},
        "security": {"verifiedBoot": p("ro.boot.verifiedbootstate"), "bootloaderLocked": p("ro.boot.flash.locked"),
                     "vbmetaState": p("ro.boot.vbmeta.device_state"), "selinux": h.selinux,
                     "debuggable": p("ro.debuggable"), "buildType": p("ro.build.type"),
                     "developerOptions": h.developer_options, "wirelessDebugging": h.adb_wifi,
                     "rootIndicators": root_indicators(props, h.selinux),
                     "rootNote": "an empty list is no proof: an unprivileged shell cannot see a hidden su"},
    }
    return dict(sanitize.deep_scrub(data))
