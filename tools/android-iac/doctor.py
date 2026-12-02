"""`android-iac doctor`: what works between this computer and the phone, and what to do when not."""

from __future__ import annotations

import os
from typing import Callable, Optional

import parse
import state
from adb import Adb, AdbError
from spec import SpecError, load

Pin = Callable[[parse.Device], Adb]  # the Adb bound to one device (`-t <id>`), so no read is ambiguous

TRAPS = (
    "wireless debugging: the connect port changes on every toggle, `adb connect <address>:<new port>`",
    "wireless debugging turns itself off when the phone leaves the WiFi network it was enabled on",
    "the fixed address is a reservation for a RANDOMIZED MAC: changing the network's privacy setting loses it",
    "every paired computer keeps a full shell on the phone: revoke the authorizations of one no longer mine",
    "a Wear OS watch drops WiFi while its phone is in Bluetooth range: wake it, or set WiFi on in its settings",
)
# The hardware reads, probed only for a device that declares `hardware`.
HARDWARE_PROBES = (
    ("features", ("shell", "pm", "list", "features")),
    ("memory", ("shell", "cat", "/proc/meminfo")),
    ("battery", ("shell", "dumpsys", "battery")),
    ("sensors", ("shell", "dumpsys", "sensorservice")),
)

# One harmless read per capability the other commands rely on.
PROBES = (
    ("properties", ("shell", "getprop")),
    ("selinux", ("shell", "getenforce")),
    ("packages", ("shell", "pm", "list", "packages", "-s")),
    ("settings", ("shell", "settings", "get", "global", "auto_time")),
    ("nfc", ("shell", "dumpsys", "nfc")),
    ("lock screen", ("shell", "cmd", "lock_settings", "get-disabled")),
    ("permissions", ("shell", "dumpsys", "package", "com.android.settings")),
)


def _line(ok: Optional[bool], what: str, detail: str = "") -> None:
    mark = {True: "ok  ", False: "FAIL", None: "--  "}[ok]
    print(f"[{mark}] {what}" + (f": {detail}" if detail else ""))


def doctor(adb: Adb, spec_path: Optional[str], local: Optional[str], transport_id: Optional[str],
           device: Optional[str] = None, pin: Optional[Pin] = None) -> int:
    """0 when every check passed, 2 when the environment blocks the other commands."""
    healthy = True
    spec = None
    try:
        spec, overlay = load(spec_path, local, device)
        _line(True, "spec", f"{spec.name}, {len(spec.settings) + len(spec.manual_settings)} settings declared")
        _line(None, "local overlay", f"read {overlay}" if overlay else "none, so private apps are not checked")
    except SpecError as e:
        healthy = False
        _line(False, "spec", str(e))

    try:
        version = adb.call("version").splitlines()
        _line(True, "adb", version[0] if version else "present")
        devices = parse.devices(adb.call("devices", "-l"))
    except AdbError as e:
        _line(False, "adb", str(e))
        return 2

    if transport_id is not None:
        devices = [d for d in devices if d.transport_id == transport_id]
    for d in devices:
        _line(d.state == "device", f"device {d.transport}:{d.transport_id}", f"{d.state}, model {d.model or '?'}")
    ready = [d for d in devices if d.state == "device"]
    if not devices:
        _line(False, "device", "none: plug USB, or pair and `adb connect` (docs/guides/android-adb-session.md)")
    elif any(d.state == "unauthorized" for d in devices):
        _line(False, "authorization", "unlock the device and accept the RSA prompt for this computer")
    chosen = None
    if ready:
        try:
            chosen = state.select(adb, transport_id, "ANDROID_SERIAL" in os.environ,
                                  spec.model if spec is not None else None)
            if len(ready) > 1:
                _line(True, "selection", f"{chosen.transport}:{chosen.transport_id}, the one whose model is declared")
        except AdbError as e:
            _line(False, "selection", str(e))
    if chosen is None:
        healthy = False
    else:
        target = pin(chosen) if pin is not None else adb
        props = parse.getprop(target.try_call("shell", "getprop") or "")
        if spec is not None:
            for want, key in ((spec.manufacturer, "ro.product.manufacturer"), (spec.model, "ro.product.model")):
                got = props.get(key)
                if want is None:
                    _line(None, key, f"not declared yet; the device says {got!r}")
                else:
                    match = got is not None and got.lower() == want.lower()
                    healthy &= match
                    _line(match, key, f"device {got!r}, spec {want!r}" if got is not None else "did not answer: identity unproven")
        _line(None, "android", f"{props.get('ro.build.version.release', '?')} (API {props.get('ro.build.version.sdk', '?')})")
        probes = PROBES + (HARDWARE_PROBES if spec is not None and spec.hardware is not None else ())
        for name, probe in probes:
            _line(target.try_call(*probe) is not None, f"read {name}")

    print("\nKnown traps:")
    for t in TRAPS:
        print(f"  - {t}")
    return 0 if healthy else 2
