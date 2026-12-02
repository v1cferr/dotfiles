"""Several devices: selection by declared identity, a Wear OS watch's hardware report, its drift,
redaction of what a watch dump carries (serials, a hostname, heart rate readings), and read-only."""

from __future__ import annotations

import contextlib
import copy
import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from typing import Any, Optional, Sequence

import cli
import compare
import hardware
import state
from adb import Adb, AdbError, MultipleDevices, NoDevice, Refused, Result, Unauthorized, allowed
from compare import Status
from fake import SPEC, WATCH, FakeAdb, fixture, isolate_overlay, spec_file, watch
from spec import SpecError, load, parse

# What the watch fixtures hold and no output may: serial, MACs, account, hostname, the display's
# unique id, and the heart rate readings in sensorservice's recent events.
PRIVATE = ("RWATCHSYNTHETIC", "0000SERIALSYNTHETIC", "02:00:5e:10:00:02", "02:00:5e:10:00:03",
           "someone@example.com", "secret-host", "1234567890123456", "71.00", "7342.00", "9.81")


def findings(answers: dict[tuple[str, ...], Any], data: dict[str, Any] = WATCH) -> dict[str, compare.Finding]:
    spec = parse(data)
    return {f.check: f for f in compare.findings(spec, state.observe(Adb(FakeAdb(answers)), spec))}


class Selection(unittest.TestCase):
    def two(self) -> Adb:
        return Adb(FakeAdb({("devices", "-l"): fixture("devices-phone-and-watch.txt")}))

    def test_the_declared_model_picks_among_several(self) -> None:
        self.assertEqual(state.select(self.two(), model="SM-L330").transport_id, "5")
        self.assertEqual(state.select(self.two(), model="motorola edge 70 fusion").transport_id, "2")

    def test_no_model_or_an_absent_one_refuses(self) -> None:
        with self.assertRaises(MultipleDevices):
            state.select(self.two())
        with self.assertRaisesRegex(NoDevice, "no ready device is a SM-R999"):
            state.select(self.two(), model="SM-R999")

    def test_a_lone_phone_is_not_taken_for_the_watch(self) -> None:
        adb = Adb(FakeAdb({("devices", "-l"): fixture("devices-two.txt")}))
        with self.assertRaises(NoDevice):
            state.select(adb, model="SM-L330")

    def test_unauthorized_and_offline_watch(self) -> None:
        with self.assertRaises(Unauthorized):
            state.select(Adb(FakeAdb({("devices", "-l"): fixture("devices-watch-unauthorized.txt")})), model="SM-L330")
        with self.assertRaisesRegex(NoDevice, "offline"):
            state.select(Adb(FakeAdb({("devices", "-l"): fixture("devices-watch-offline.txt")})), model="SM-L330")
        with self.assertRaises(NoDevice):
            state.select(Adb(FakeAdb({("devices", "-l"): fixture("devices-none.txt")})), model="SM-L330")

    def test_identity_mismatch_and_missing_identity_refuse(self) -> None:
        with self.assertRaisesRegex(AdbError, "this is not test-watch"):
            state.observe(Adb(FakeAdb({**watch(), ("shell", "getprop"): fixture("getprop.txt")})), parse(WATCH))
        with self.assertRaisesRegex(AdbError, "cannot prove this is test-watch"):
            state.observe(Adb(FakeAdb({**watch(), ("shell", "getprop"): Result(1, "", "error: closed")})), parse(WATCH))


class Hardware(unittest.TestCase):
    def test_report_parses_and_redacts(self) -> None:
        props = {k: v for k, v in (line[1:-1].split("]: [") for line in fixture("getprop-watch.txt").splitlines())}
        h = hardware.read(Adb(FakeAdb(watch())), props)
        r = hardware.report(h, props)
        out = json.dumps(r)
        for secret in PRIVATE:
            self.assertNotIn(secret, out, secret)
        self.assertEqual(r["identity"]["formFactor"], "watch")
        self.assertEqual(r["processor"]["cores"], 5)
        self.assertEqual(r["processor"]["cpuParts"], ["0xd4b", "0xd4d"])
        self.assertEqual(r["memory"]["totalMiB"], 1824)
        self.assertEqual(r["display"], {"physicalWidth": 480, "physicalHeight": 480, "physicalDensity": 340,
                                        "refreshHz": [1, 60]})
        self.assertEqual(r["battery"]["level"], 81)  # the first `level`, not the vendor block's
        self.assertEqual(r["battery"]["status"], "charging")
        self.assertEqual(r["battery"]["plugged"], ["Wireless"])
        self.assertEqual(r["battery"]["temperatureC"], 31.2)
        self.assertNotIn("designCapacityMah", r["battery"])  # not exposed: never guessed
        self.assertEqual(r["connectivity"]["telephony"], False)
        self.assertEqual(r["connectivity"]["nfc"], True)
        self.assertIn("android.sensor.heart_rate", r["sensors"])
        self.assertEqual(r["os"]["kernel"], "6.6.0-synthetic")
        self.assertEqual(r["os"]["versionProps"], {"ro.build.version.oneui": "80000",
                                                   "ro.cw_build.wear_sdk.version": "6.0.0"})
        self.assertEqual(r["security"]["rootIndicators"], [])

    def test_failed_reads_are_unknown_not_guessed(self) -> None:
        h = hardware.read(Adb(FakeAdb({})), {})
        r = hardware.report(h, {})
        self.assertIsNone(r["processor"]["cores"])
        self.assertIsNone(r["memory"]["totalMiB"])
        self.assertEqual(r["battery"], {})
        self.assertEqual(set(r["connectivity"].values()), {None})
        self.assertIsNone(r["sensors"])

    def test_root_indicators_name_what_they_saw(self) -> None:
        got = hardware.root_indicators({"ro.debuggable": "1", "ro.build.type": "userdebug"}, "Permissive")
        self.assertEqual(got, ["ro.debuggable=1", "ro.build.type=userdebug", "selinux=Permissive"])


class Drift(unittest.TestCase):
    def test_healthy_watch_is_in_sync(self) -> None:
        fs = findings(watch())
        for check in ("hardware abi", "hardware cpu cores", "hardware ram", "hardware display",
                      "feature android.hardware.type.watch", "feature android.hardware.telephony",
                      "sensor android.sensor.heart_rate", "nfc", "selinux", "package com.android.nfc"):
            self.assertEqual(fs[check].status, Status.IN_SYNC, check)

    def test_drift_on_each_hardware_check(self) -> None:
        answers = {**watch(), ("shell", "pm", "list", "features"): "feature:android.hardware.telephony\n",
                   ("shell", "cat", "/proc/meminfo"): "MemTotal: 4000000 kB\n",
                   ("shell", "dumpsys", "sensorservice"): "", ("shell", "wm", "size"): "Physical size: 450x450\n"}
        fs = findings(answers)
        for check in ("hardware ram", "hardware display", "feature android.hardware.telephony",
                      "feature android.hardware.type.watch", "sensor android.sensor.heart_rate"):
            self.assertEqual(fs[check].status, Status.DRIFT, check)
        self.assertEqual(compare.exit_code(list(fs.values())), 1)

    def test_nfc_off_on_the_charger_is_manual_and_off_it_is_drift(self) -> None:
        off = {**watch(), ("shell", "dumpsys", "nfc"): "mState=off\n"}
        fs = findings(off)  # the fixture's battery is on a wireless charger
        self.assertEqual(fs["nfc"].status, Status.MANUAL)
        self.assertIn("off the charger", fs["nfc"].note)
        unplugged = fixture("dumpsys-battery-watch.txt").replace("Wireless powered: true", "Wireless powered: false")
        fs = findings({**off, ("shell", "dumpsys", "battery"): unplugged})
        self.assertEqual(fs["nfc"].status, Status.DRIFT)

    def test_missing_evidence_is_unknown(self) -> None:
        answers = {k: v for k, v in watch().items()
                   if k[1:3] not in (("pm", "list"), ("cat", "/proc/meminfo"), ("dumpsys", "sensorservice"))
                   or k == ("shell", "pm", "list", "packages")}
        fs = findings(answers)
        for check in ("hardware ram", "feature android.hardware.nfc", "sensor android.sensor.pressure"):
            self.assertEqual(fs[check].status, Status.UNKNOWN, check)
        self.assertNotIn(Status.IN_SYNC, {fs[c].status for c in fs if c.startswith(("feature", "sensor"))})

    def test_the_spec_rejects_bad_hardware(self) -> None:
        for bad in ({"cpuCores": 0}, {"ramMiB": {"min": 3, "max": 2}}, {"ramMiB": 2048},
                    {"display": {"width": 480}}, {"features": {"present": ["a.b"], "absent": ["a.b"]}},
                    {"sensors": ["Heart Rate"]}, {"cpu": 5}):
            data = copy.deepcopy(WATCH)
            data["hardware"] = bad
            with self.assertRaises(SpecError, msg=json.dumps(bad)):
                parse(data)


class ReadOnly(unittest.TestCase):
    def test_hardware_reads_are_fixed_shapes(self) -> None:
        for good in (("shell", "cat", "/proc/cpuinfo"), ("shell", "dumpsys", "sensorservice"),
                     ("shell", "cat", "/sys/devices/system/cpu/cpu4/cpufreq/cpuinfo_max_freq")):
            self.assertTrue(allowed(good), good)
        for bad in (("shell", "cat", "/data/system/users/0.xml"), ("shell", "cat", "/proc/cpuinfo;reboot"),
                    ("shell", "cat", "/sys/devices/system/cpu/cpu0/../../../../data/x"),
                    ("shell", "cat", "/proc/cpuinfo", "/proc/meminfo"), ("shell", "df", "-k", "/"),
                    ("shell", "dumpsys", "battery", "set", "level", "5"), ("shell", "uname", "-a;id"),
                    ("shell", "wm", "size", "100x100"), ("shell", "wm", "density", "reset")):
            self.assertFalse(allowed(bad), bad)

    def test_a_device_with_no_managed_block_cannot_write(self) -> None:
        fake = FakeAdb(watch())
        adb = Adb(fake, writable=False)
        with self.assertRaisesRegex(Refused, "read-only"):
            adb.write("shell", "settings", "put", "global", "auto_time", "1")
        self.assertEqual(fake.calls, [])

    def test_a_watch_session_only_ever_reads(self) -> None:
        tmp = Path(tempfile.mkdtemp())
        isolate_overlay(tmp)
        fake = FakeAdb(watch())
        with contextlib.redirect_stdout(io.StringIO()) as out:
            for command in ("hardware", "inspect", "diff"):
                cli.main(["--spec", spec_file(tmp, WATCH), command], fake)
        self.assertTrue(fake.calls)
        for call in fake.calls:
            self.assertTrue(allowed(call), call)
        for secret in PRIVATE:
            self.assertNotIn(secret, out.getvalue(), secret)


class Inventory(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp())
        isolate_overlay(self.tmp)
        self.specs = self.tmp / "specs"
        self.specs.mkdir()
        (self.specs / "test-phone.json").write_text(json.dumps(SPEC))
        (self.specs / "test-watch.json").write_text(json.dumps(WATCH))
        self.env = {"ANDROID_IAC_SPECS": str(self.specs), "ANDROID_IAC_DEFAULT": "test-phone",
                    "ANDROID_IAC_SPEC": str(self.specs / "test-phone.json")}
        self.saved = {k: os.environ.get(k) for k in self.env}
        os.environ.update(self.env)
        (self.tmp / "android-iac").mkdir()
        (self.tmp / "android-iac" / "local.json").write_text(json.dumps({"mustBeInstalled": ["br.example.bank"]}))

    def tearDown(self) -> None:
        for k, v in self.saved.items():
            if v is None:
                os.environ.pop(k, None)
            else:
                os.environ[k] = v

    def run_cli(self, argv: Sequence[str], answers: Optional[dict[tuple[str, ...], Any]] = None) -> tuple[int, str, str]:
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            try:
                code = cli.main(list(argv), FakeAdb(watch() if answers is None else answers))
            except SystemExit as e:
                code = int(e.code or 0)
        return code, out.getvalue(), err.getvalue()

    def test_device_picks_its_spec_and_its_own_overlay(self) -> None:
        spec, overlay = load(None, None, "test-watch")
        self.assertEqual(spec.name, "test-watch")
        self.assertIsNone(overlay)  # the phone's apps never cross over to the watch
        spec, overlay = load(None, None, None)
        self.assertEqual((spec.name, spec.must_be_installed), ("test-phone", ["br.example.bank"]))

    def test_unknown_device_and_two_declarations_refuse(self) -> None:
        code, _, err = self.run_cli(["--device", "nope", "diff"])
        self.assertEqual(code, 2)
        self.assertIn("one of: test-phone, test-watch", err)
        code, _, _ = self.run_cli(["--device", "test-watch", "--spec", "x.json", "diff"])
        self.assertEqual(code, 2)

    def test_watch_diff_with_the_phone_attached_too(self) -> None:
        code, out, _ = self.run_cli(["--device", "test-watch", "diff"])
        self.assertEqual(code, 3, out)  # the lock screen stays manual
        self.assertIn("test-watch: 1 manual", out)
        self.assertNotIn("(local)", out)

    def test_backward_compatible_default_is_the_phone(self) -> None:
        answers = {**watch(), ("devices", "-l"): fixture("devices-one.txt"),
                   ("shell", "getprop"): fixture("getprop.txt")}
        code, out, _ = self.run_cli(["diff"], answers)
        self.assertIn("test-phone:", out)
        self.assertIn(code, (1, 3))


class Audit(unittest.TestCase):
    """A watch with no address: --endpoint, or a numbered pick among what mDNS announces."""

    AVAHI = ("=;wlan0;IPv4;adb-SYN1;_adb-tls-connect._tcp;local;a.local;192.168.1.31;40123;\n"
             "=;wlan0;IPv4;adb-SYN2;_adb-tls-connect._tcp;local;b.local;192.168.1.50;41234;\n")

    def setUp(self) -> None:
        self.tmp = Path(tempfile.mkdtemp())
        isolate_overlay(self.tmp)
        self.path = spec_file(self.tmp, WATCH)

    def run_audit(self, picks: list[str], endpoint: Optional[str] = None,
                  devices_after: str = "devices-phone-and-watch.txt") -> tuple[int, FakeAdb, str]:
        fake = Connecting(devices_after)
        answers = iter(picks)
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            code = cli.audit(Adb(fake), parse(WATCH), (self.path, None), False, None, fake,
                             ask=lambda prompt, secret: next(answers), browse=lambda service: self.AVAHI,
                             endpoint=endpoint)
        return code, fake, out.getvalue()

    def test_pick_among_mdns_then_disconnect(self) -> None:
        code, fake, out = self.run_audit(["2"])
        self.assertEqual(code, 3, out)
        self.assertIn(("connect", "192.168.1.50:41234"), fake.calls)
        self.assertEqual(fake.calls[-1], ("disconnect", "192.168.1.50:41234"))
        self.assertIn("== hardware ==", out)
        self.assertNotIn("== plan ==", out)  # nothing managed, nothing planned

    def test_explicit_endpoint_and_a_bad_one(self) -> None:
        code, fake, _ = self.run_audit([], endpoint="192.168.1.50:41234")
        self.assertEqual(code, 3)
        code, fake, out = self.run_audit([], endpoint="watch.local:1")
        self.assertEqual(code, 2)
        self.assertIn("not IPv4:port", out)

    def test_picking_the_phone_refuses_and_still_disconnects(self) -> None:
        code, fake, out = self.run_audit(["1"], devices_after="devices-one.txt")
        self.assertEqual(code, 2)
        self.assertIn("no ready device is a SM-L330", out)
        self.assertEqual(fake.calls[-1], ("disconnect", "192.168.1.31:40123"))

    def test_a_pick_out_of_range(self) -> None:
        code, _, out = self.run_audit(["7"])
        self.assertEqual(code, 2)
        self.assertIn("not one of 1-2", out)


class Connecting(FakeAdb):
    """No device until `connect`; then `devices -l` lists `after`. Already paired."""

    def __init__(self, after: str) -> None:
        super().__init__({**watch(), ("devices", "-l"): fixture("devices-none.txt")})
        self.after = after

    def __call__(self, args: Sequence[str], input: Optional[str] = None) -> Result:
        if args and args[0] in ("connect", "disconnect"):
            self.calls.append(tuple(args))
            if args[0] == "connect":
                self.answers[("devices", "-l")] = fixture(self.after)
                return Result(0, f"connected to {args[1]}", "")
            return Result(0, f"disconnected {args[1]}", "")
        return super().__call__(args, input)


if __name__ == "__main__":
    unittest.main()
