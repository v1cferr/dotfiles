"""Several devices: selection by declared identity, a device with no fixed address, a per-device
overlay, and a device with nothing managed that can never be written to."""

from __future__ import annotations

import contextlib
import io
import json
import os
import tempfile
import unittest
from pathlib import Path
from typing import Any, Optional, Sequence

import cli
import state
from adb import Adb, AdbError, MultipleDevices, NoDevice, Refused, Result, Unauthorized
from fake import SPEC, WATCH, FakeAdb, fixture, isolate_overlay, spec_file, watch
from spec import load, parse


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


class ReadOnly(unittest.TestCase):
    def test_a_device_with_no_managed_block_cannot_write(self) -> None:
        fake = FakeAdb(watch())
        adb = Adb(fake, writable=False)
        with self.assertRaisesRegex(Refused, "read-only"):
            adb.write("shell", "settings", "put", "global", "auto_time", "1")
        self.assertEqual(fake.calls, [])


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
