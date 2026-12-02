"""Declared against observed. No evidence is UNKNOWN, never in sync."""

from __future__ import annotations

import datetime as dt
from dataclasses import asdict, dataclass
from enum import Enum
from typing import Any, Optional

import plan
import sanitize
from spec import Spec
from state import Observed


class Status(str, Enum):
    IN_SYNC = "in-sync"
    DRIFT = "drift"
    UNSUPPORTED = "unsupported"
    UNKNOWN = "unknown"
    MANUAL = "manual"


@dataclass(frozen=True)
class Finding:
    status: Status
    check: str
    observed: Optional[str]
    expected: Optional[str]
    note: str = ""

    def as_dict(self) -> dict[str, Any]:
        return dict(sanitize.deep_scrub({**asdict(self), "status": self.status.value}))


def _eq(check: str, got: Optional[str], want: Optional[str], note: str = "") -> Finding:
    if got is None:
        return Finding(Status.UNKNOWN, check, None, want, note or "the device did not answer")
    return Finding(Status.IN_SYNC if got == want else Status.DRIFT, check, got, want, note)


def _nfc(want: str, o: Observed) -> Finding:
    """A Galaxy watch turns NFC off on its charger: off while plugged in is no evidence of its
    state in use, so it is manual there, and drift only off the charger."""
    f = _eq("nfc", o.nfc, want)
    plugged = (o.hardware.battery.get("plugged") or ["none"]) if o.hardware is not None else ["none"]
    if f.status is Status.DRIFT and plugged != ["none"]:
        return Finding(Status.MANUAL, "nfc", o.nfc, want,
                       f"on power ({', '.join(plugged).lower()}): re-read it off the charger")
    return f


def _patch(spec: Spec, o: Observed, today: dt.date) -> list[Finding]:
    if spec.max_patch_age_days is None:
        return []
    raw = o.props.get("ro.build.version.security_patch")
    want = f"<= {spec.max_patch_age_days} days old"
    try:
        age = (today - dt.date.fromisoformat(raw or "")).days
    except ValueError:
        return [Finding(Status.UNKNOWN, "security patch", raw, want, "unreadable patch level")]
    ok = age <= spec.max_patch_age_days
    return [Finding(Status.IN_SYNC if ok else Status.DRIFT, "security patch", f"{raw} ({age} days)", want,
                    "" if ok else "install the pending system update (Settings, System, Software update)")]


def _settings(spec: Spec, o: Observed) -> list[Finding]:
    out = []
    for (ns, key), want in sorted(spec.settings.items()):
        check = f"setting {ns}.{key}"
        if (ns, key) not in o.settings:
            out.append(Finding(Status.UNKNOWN, check, None, want, "the read failed"))
            continue
        got = o.settings[(ns, key)]
        shown = sanitize.setting_value(key, got)
        if want is None:
            out.append(Finding(Status.IN_SYNC if got is None else Status.DRIFT, check, shown, None))
        elif got is None:
            out.append(Finding(Status.UNKNOWN, check, None, want, "unset: the default applies, and it is not readable"))
        else:
            out.append(Finding(Status.IN_SYNC if got == want else Status.DRIFT, check, shown, want))
    for (ns, key), want in sorted(spec.manual_settings.items()):
        check = f"setting {ns}.{key}"
        got = o.settings.get((ns, key))
        if (ns, key) not in o.settings:
            out.append(Finding(Status.UNKNOWN, check, None, want, "the read failed"))
        elif got == want or (got is None and want in (None, "0")):
            out.append(Finding(Status.IN_SYNC, check, got, want))
        else:
            out.append(Finding(Status.MANUAL, check, sanitize.setting_value(key, got), want,
                               "turn it off on the phone once the audit is done"))
    return out


def _packages(spec: Spec, o: Observed) -> list[Finding]:
    out = []
    if o.installed is None or o.enabled is None:
        return [Finding(Status.UNKNOWN, f"package {p}", None, "enabled", "the package list failed")
                for p in [*spec.must_be_enabled, *spec.must_be_installed]]
    for pkg in spec.must_be_enabled:
        if pkg not in o.installed:
            out.append(Finding(Status.UNSUPPORTED, f"package {pkg}", "absent", "enabled",
                               "not on this build: drop it from the spec or name the vendor's package"))
        else:
            out.append(Finding(Status.IN_SYNC if pkg in o.enabled else Status.DRIFT, f"package {pkg}",
                               "enabled" if pkg in o.enabled else "disabled", "enabled"))
    for pkg in spec.must_be_installed:
        got = "absent" if pkg not in o.installed else "enabled" if pkg in o.enabled else "disabled"
        out.append(Finding(Status.IN_SYNC if got == "enabled" else Status.DRIFT, f"app {pkg} (local)", got,
                           "enabled", "" if got == "enabled" else "install or enable it from the Play Store"))
    return out


def _hardware(spec: Spec, o: Observed) -> list[Finding]:
    """Expected hardware against what the device reports; a read that failed is unknown."""
    hs, h = spec.hardware, o.hardware
    if hs is None or h is None:
        return []
    out = []
    if hs.abi is not None:
        out.append(_eq("hardware abi", o.props.get("ro.product.cpu.abi"), hs.abi))
    if hs.cpu_cores is not None:
        out.append(_eq("hardware cpu cores", None if h.cpu_possible is None else str(h.cpu_possible),
                       str(hs.cpu_cores), "from /sys/devices/system/cpu/possible"))
    if hs.ram_mib is not None:
        lo, hi = hs.ram_mib
        want = f"{lo}-{hi} MiB"
        if h.mem_total_kib is None:
            out.append(Finding(Status.UNKNOWN, "hardware ram", None, want, "/proc/meminfo did not answer"))
        else:
            mib = h.mem_total_kib // 1024
            out.append(Finding(Status.IN_SYNC if lo <= mib <= hi else Status.DRIFT, "hardware ram",
                               f"{mib} MiB", want, "MemTotal: the kernel and firmware keep a share of the nominal RAM"))
    if hs.display is not None:
        w, ht = h.display.get("physicalWidth"), h.display.get("physicalHeight")
        out.append(_eq("hardware display", None if w is None else f"{w}x{ht}", f"{hs.display[0]}x{hs.display[1]}",
                       "`wm size`, physical"))
    for feat, want_present in [*((f, True) for f in hs.features_present), *((f, False) for f in hs.features_absent)]:
        want = "present" if want_present else "absent"
        if h.features is None:
            out.append(Finding(Status.UNKNOWN, f"feature {feat}", None, want, "`pm list features` did not answer"))
        else:
            got = "present" if feat in h.features else "absent"
            out.append(Finding(Status.IN_SYNC if got == want else Status.DRIFT, f"feature {feat}", got, want))
    for sensor in hs.sensors:
        if h.sensors is None:
            out.append(Finding(Status.UNKNOWN, f"sensor {sensor}", None, "listed", "`dumpsys sensorservice` did not answer"))
        else:
            got = "listed" if sensor in h.sensors else "not listed"
            out.append(Finding(Status.IN_SYNC if got == "listed" else Status.DRIFT, f"sensor {sensor}", got, "listed"))
    return out


def findings(spec: Spec, o: Observed, today: Optional[dt.date] = None) -> list[Finding]:
    out = [_eq(f"prop {k}", o.props.get(k), v) for k, v in sorted(spec.props.items())]
    if spec.selinux is not None:
        out.append(_eq("selinux", o.selinux, spec.selinux))
    if spec.nfc is not None:
        out.append(_nfc(spec.nfc, o))
    if spec.lock_screen_required:
        if o.lock_disabled is None:
            out.append(Finding(Status.UNKNOWN, "lock screen", None, "secure", "the device did not answer"))
        elif o.lock_disabled:
            out.append(Finding(Status.DRIFT, "lock screen", "disabled", "secure", "set a PIN, pattern or password"))
        else:
            out.append(Finding(Status.MANUAL, "lock screen", "not disabled", "secure",
                               "a swipe lock reads the same: confirm a PIN or password by eye"))
    out += _patch(spec, o, today or dt.date.today())
    out += _settings(spec, o)
    out += _packages(spec, o)
    out += _hardware(spec, o)
    status = {"in-sync": Status.IN_SYNC, "change": Status.DRIFT, "blocked": Status.UNKNOWN}
    for c in plan.checks(spec, o):
        before = c.op.before  # what a fix would start from; in sync, the phone already reads `after`
        if c.state == "in-sync" and c.op.kind != "settings-put":
            before = "absent" if c.note == "not installed" else c.op.after
        if c.op.kind == "settings-put":
            before = sanitize.setting_value(c.op.target, before)
        note = c.note or ("managed: `android-iac plan` lists the fix" if c.state == "change" else "")
        out.append(Finding(status[c.state], f"managed {c.op.target}", before, c.op.after, note))
    if o.permissions is not None:
        for pkg, perms in sorted(o.permissions.items()):
            for perm in sorted(perms & set(spec.flagged_permissions)):
                out.append(Finding(Status.MANUAL, f"permission {pkg}", perm.rsplit(".", 1)[-1], None,
                                   "review: does this app need it?"))
    return out


def exit_code(fs: list[Finding]) -> int:
    """0 in sync, 1 drift, 3 nothing drifted but some evidence is missing or needs a person."""
    statuses = {f.status for f in fs}
    if Status.DRIFT in statuses:
        return 1
    if statuses & {Status.UNKNOWN, Status.MANUAL, Status.UNSUPPORTED}:
        return 3
    return 0
