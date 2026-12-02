"""A scripted adb: each argv maps to fixture text, a failure, or a timeout. Nothing touches a device."""

from __future__ import annotations

import json
import os
from pathlib import Path
from typing import Any, Sequence, Union

from adb import CommandFailed, Result

FIXTURES = Path(__file__).parent / "fixtures"
SPEC: dict[str, Any] = {
    "name": "test-phone", "manufacturer": "motorola", "model": None, "address": "192.168.1.31",
    "security": {
        "props": {"ro.boot.verifiedbootstate": "green", "ro.boot.flash.locked": "1",
                  "ro.boot.vbmeta.device_state": "locked", "ro.build.type": "user"},
        "selinux": "Enforcing", "nfc": "on", "lockScreenRequired": True, "maxPatchAgeDays": 120},
    "settings": {"global": {"auto_time": "1", "stay_on_while_plugged_in": "0"},
                 "secure": {"enabled_accessibility_services": None}},
    "manualSettings": {"global": {"adb_enabled": "0"}},
    "packages": {"mustBeEnabled": ["com.android.nfc", "com.android.vending", "com.motorola.absent"]},
    "permissions": {"flagged": ["android.permission.RECORD_AUDIO", "android.permission.READ_SMS"]},
}

# A Wear OS watch: no address, a hardware block, nothing managed (so nothing is ever writable).
WATCH: dict[str, Any] = {
    "name": "test-watch", "manufacturer": "samsung", "model": "SM-L330",
    "security": {"props": {"ro.boot.verifiedbootstate": "green", "ro.boot.flash.locked": "1"},
                 "selinux": "Enforcing", "nfc": "on", "lockScreenRequired": True, "maxPatchAgeDays": 120},
    "settings": {"global": {"auto_time": "1"}},
    "hardware": {"abi": "arm64-v8a", "cpuCores": 5, "ramMiB": {"min": 1536, "max": 2048},
                 "display": {"width": 480, "height": 480},
                 "features": {"present": ["android.hardware.type.watch", "android.hardware.nfc"],
                              "absent": ["android.hardware.telephony"]},
                 "sensors": ["android.sensor.heart_rate", "android.sensor.pressure"]},
    "packages": {"mustBeEnabled": ["com.android.nfc"]},
}

Answer = Union[str, Result, Exception]


def fixture(name: str) -> str:
    return (FIXTURES / name).read_text()


def healthy() -> dict[tuple[str, ...], Answer]:
    return {
        ("version",): "Android Debug Bridge version 1.0.41\n",
        ("devices", "-l"): fixture("devices-one.txt"),
        ("shell", "getprop"): fixture("getprop.txt"),
        ("shell", "getenforce"): "Enforcing\n",
        ("shell", "dumpsys", "nfc"): fixture("dumpsys-nfc.txt"),
        ("shell", "cmd", "lock_settings", "get-disabled"): "false\n",
        ("shell", "pm", "list", "packages"): fixture("pm-all.txt"),
        ("shell", "pm", "list", "packages", "-e"): fixture("pm-enabled.txt"),
        ("shell", "pm", "list", "packages", "-d"): fixture("pm-disabled.txt"),
        ("shell", "pm", "list", "packages", "-3"): fixture("pm-third.txt"),
        ("shell", "pm", "list", "packages", "-s"): fixture("pm-all.txt"),
        ("shell", "settings", "get", "global", "auto_time"): "1\n",
        ("shell", "settings", "get", "global", "stay_on_while_plugged_in"): "0\n",
        ("shell", "settings", "get", "secure", "enabled_accessibility_services"): "null\n",
        ("shell", "settings", "get", "global", "adb_enabled"): "1\n",
        ("shell", "settings", "list", "global"): fixture("settings-global.txt"),
        ("shell", "settings", "list", "secure"): "",
        ("shell", "settings", "list", "system"): "",
        ("shell", "dumpsys", "package", "org.example.notes"): fixture("dumpsys-package.txt"),
        ("shell", "dumpsys", "package", "br.example.bank"): "",
        ("shell", "dumpsys", "package", "com.android.settings"): "",
    }


def watch() -> dict[tuple[str, ...], Answer]:
    """A healthy watch: the phone's answers where they are shared, the hardware reads on top."""
    freq = "/sys/devices/system/cpu/cpu{}/cpufreq/cpuinfo_max_freq"
    cpufreq: dict[tuple[str, ...], Answer] = {("shell", "cat", freq.format(n)): "1500000\n" for n in range(5)}
    return {
        **healthy(),
        ("devices", "-l"): fixture("devices-phone-and-watch.txt"),
        ("shell", "getprop"): fixture("getprop-watch.txt"),
        ("shell", "pm", "list", "packages", "-e"): "package:com.android.nfc\n",
        ("shell", "pm", "list", "packages"): "package:com.android.nfc\n",
        ("shell", "cat", "/proc/cpuinfo"): fixture("cpuinfo-watch.txt"),
        ("shell", "cat", "/proc/meminfo"): fixture("meminfo-watch.txt"),
        ("shell", "cat", "/sys/devices/system/cpu/possible"): "0-4\n",
        **cpufreq,
        ("shell", "uname", "-a"): "Linux secret-host 6.6.0-synthetic #1 SMP PREEMPT armv8l Toybox\n",
        ("shell", "df", "-k", "/data"): fixture("df-watch.txt"),
        ("shell", "wm", "size"): "Physical size: 480x480\n",
        ("shell", "wm", "density"): "Physical density: 340\n",
        ("shell", "dumpsys", "battery"): fixture("dumpsys-battery-watch.txt"),
        ("shell", "dumpsys", "sensorservice"): fixture("dumpsys-sensorservice-watch.txt"),
        ("shell", "dumpsys", "display"): fixture("dumpsys-display-watch.txt"),
        ("shell", "pm", "list", "features"): fixture("features-watch.txt"),
        ("shell", "settings", "get", "global", "development_settings_enabled"): "1\n",
        ("shell", "settings", "get", "global", "adb_wifi_enabled"): "1\n",
    }


class FakeAdb:
    def __init__(self, answers: dict[tuple[str, ...], Answer]) -> None:
        self.answers = answers
        self.calls: list[tuple[str, ...]] = []
        self.inputs: list[str | None] = []

    def __call__(self, args: Sequence[str], input: str | None = None) -> Result:
        key = tuple(args)
        self.calls.append(key)
        self.inputs.append(input)
        answer = self.answers.get(key, Result(1, "", "error: unknown command for this fake"))
        if isinstance(answer, Exception):
            raise answer
        return answer if isinstance(answer, Result) else Result(0, answer, "")


def timeout() -> CommandFailed:
    return CommandFailed("adb shell getenforce timed out after 20s")


def spec_file(tmp: Path, data: Any = None) -> str:
    path = tmp / "spec.json"
    path.write_text(json.dumps(SPEC if data is None else data))
    return str(path)


def isolate_overlay(tmp: Path) -> None:
    """Point XDG_CONFIG_HOME at an empty place, so a real ~/.config overlay never leaks into a test."""
    os.environ["XDG_CONFIG_HOME"] = str(tmp)
    os.environ.pop("ANDROID_SERIAL", None)
