"""The ONLY place android-iac runs a process: every argv is checked against a read-only allowlist."""

from __future__ import annotations

import re
import shutil
import subprocess
from dataclasses import dataclass
from typing import Callable, Optional, Sequence

NAMESPACES = frozenset({"global", "secure", "system"})
PM_FILTERS = frozenset({"-d", "-e", "-s", "-3"})
SETTING_KEY = re.compile(r"^[A-Za-z0-9_.]{1,128}$")
PACKAGE = re.compile(r"^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$")
PERMISSION = re.compile(r"^android\.permission\.[A-Z0-9_]{1,64}$")
WRITE_VALUE = re.compile(r"^[A-Za-z0-9_.:/$-]{1,256}$")  # numbers and package/component names only
ENDPOINT = re.compile(r"^\d{1,3}(\.\d{1,3}){3}:\d{1,5}$")
TIMEOUT_S = 20

# Hardware reads: fixed files and fixed argv only, never a path or a glob the caller chooses.
HARDWARE_READS = frozenset({
    ("shell", "cat", "/proc/cpuinfo"), ("shell", "cat", "/proc/meminfo"),
    ("shell", "cat", "/sys/devices/system/cpu/possible"),
    ("shell", "cat", "/sys/class/power_supply/battery/charge_full_design"),
    ("shell", "uname", "-a"), ("shell", "df", "-k", "/data"), ("shell", "wm", "size"),
    ("shell", "wm", "density"), ("shell", "dumpsys", "battery"), ("shell", "dumpsys", "sensorservice"),
    ("shell", "dumpsys", "display"), ("shell", "pm", "list", "features"),
})
CPUFREQ = re.compile(r"^/sys/devices/system/cpu/cpu\d{1,2}/cpufreq/cpuinfo_max_freq$")


class AdbError(Exception):
    """A failure the user can act on; the message says how."""


class AdbMissing(AdbError):
    pass


class NoDevice(AdbError):
    pass


class Unauthorized(AdbError):
    pass


class MultipleDevices(AdbError):
    pass


class CommandFailed(AdbError):
    pass


class Refused(AdbError):
    """An argv outside the allowlist. Raised BEFORE anything runs: phase 1 never writes."""


@dataclass(frozen=True)
class Result:
    code: int
    stdout: str
    stderr: str


Runner = Callable[..., Result]  # (args, input=None): input feeds stdin, so a secret stays off argv


def allowed(args: Sequence[str]) -> bool:
    """True only for the read-only shapes phase 1 needs. Arguments reach a remote shell, so
    every free-form one is matched against a strict pattern first."""
    a = list(args)
    if a in (["version"], ["devices", "-l"], ["shell", "getprop"], ["shell", "getenforce"],
             ["shell", "dumpsys", "nfc"], ["shell", "cmd", "lock_settings", "get-disabled"]):
        return True
    if tuple(a) in HARDWARE_READS:
        return True
    if a[:2] == ["shell", "cat"] and len(a) == 3:
        return bool(CPUFREQ.match(a[2]))
    if a[:4] == ["shell", "pm", "list", "packages"]:
        rest = a[4:]
        return len(rest) <= 1 and all(f in PM_FILTERS for f in rest)
    if a[:3] == ["shell", "settings", "get"] and len(a) == 5:
        return a[3] in NAMESPACES and bool(SETTING_KEY.match(a[4]))
    if a[:3] == ["shell", "settings", "list"] and len(a) == 4:
        return a[3] in NAMESPACES
    if a[:3] == ["shell", "dumpsys", "package"] and len(a) == 4:
        return bool(PACKAGE.match(a[3]))
    return False


def allowed_write(args: Sequence[str]) -> bool:
    """Phase 2's writes: each one reversible by another shape in this list. Nothing runs them yet;
    `plan` only refuses an operation that could never pass here."""
    a = list(args)
    if a[:3] in (["shell", "settings", "put"], ["shell", "settings", "delete"]):
        n = 6 if a[2] == "put" else 5
        return (len(a) == n and a[3] in NAMESPACES and bool(SETTING_KEY.match(a[4]))
                and (n == 5 or bool(WRITE_VALUE.match(a[5]))))
    if a[:2] == ["shell", "pm"] and len(a) == 6 and a[2] in ("disable-user", "enable"):
        return a[3:5] == ["--user", "0"] and bool(PACKAGE.match(a[5]))
    if a[:2] == ["shell", "pm"] and len(a) == 5 and a[2] in ("revoke", "grant"):
        return bool(PACKAGE.match(a[3])) and bool(PERMISSION.match(a[4]))
    return False


def allowed_session(args: Sequence[str]) -> bool:
    """The host-side session commands `audit` runs: they change what this computer's adb server
    is connected to, never anything on the phone. The pairing code goes through stdin."""
    a = list(args)
    return len(a) == 2 and a[0] in ("connect", "disconnect", "pair") and bool(ENDPOINT.match(a[1]))


def subprocess_runner(target: Sequence[str] = ()) -> Runner:
    """The real runner. `target` is `-s <serial>` or `-t <id>`, prepended after the check."""
    exe = shutil.which("adb")

    def run(args: Sequence[str], input: Optional[str] = None) -> Result:
        if exe is None:
            raise AdbMissing("adb is not on PATH: install android-tools (modules/home/apps/android.nix)")
        try:
            p = subprocess.run([exe, *target, *args], capture_output=True, text=True,
                               timeout=TIMEOUT_S, check=False, input=input)
        except subprocess.TimeoutExpired as e:
            raise CommandFailed(f"adb {' '.join(args)} timed out after {TIMEOUT_S}s") from e
        return Result(p.returncode, p.stdout, p.stderr)

    return run


class Adb:
    """Allowlisted access to one adb target: reads through `call`, writes only through `write`,
    and only when the device declares a `managed` block (`writable`); otherwise never."""

    def __init__(self, runner: Runner, writable: bool = False) -> None:
        self._run = runner
        self.writable = writable

    def call(self, *args: str) -> str:
        if not allowed(args):
            raise Refused(f"refused, not a read-only command: adb {' '.join(args)}")
        return self._checked(args)

    def write(self, *args: str) -> str:
        """The one door for a change on the phone: only `apply` and `rollback` open it."""
        if not self.writable:
            raise Refused(f"refused, this device is read-only (no `managed` block): adb {' '.join(args)}")
        if not allowed_write(args):
            raise Refused(f"refused, not an allowed write: adb {' '.join(args)}")
        return self._checked(args)

    def _checked(self, args: Sequence[str]) -> str:
        r = self._run(args)
        if r.code != 0:
            err = (r.stderr or r.stdout).strip().splitlines()
            last = err[-1] if err else f"exit {r.code}"
            if "unauthorized" in last:
                raise Unauthorized("the phone has not authorized this computer: accept the prompt on it")
            if "no devices" in last or "not found" in last:
                raise NoDevice("no phone reachable: connect USB or `adb connect <address>:<port>`")
            if "more than one" in last:
                raise MultipleDevices("several devices: pick one with --device or --transport-id")
            raise CommandFailed(f"adb {' '.join(args)} failed: {last}")
        return r.stdout

    def session(self, *args: str, secret: Optional[str] = None) -> str:
        """connect, disconnect or pair. adb answers these with exit 0 even on failure, so the
        caller reads the text; the secret is never echoed back in an error."""
        if not allowed_session(args):
            raise Refused(f"refused, not a session command: adb {' '.join(args)}")
        r = self._run(args, input=None if secret is None else secret + "\n")
        text = (r.stdout + r.stderr).strip()
        return text.replace(secret, "<redacted>") if secret else text

    def try_call(self, *args: str) -> Optional[str]:
        """The output, or None when the device would not answer this one read."""
        try:
            return self.call(*args)
        except CommandFailed:
            return None
