"""cli's glue: the held-back file, and the batched inputDrvs."""

import argparse
import hashlib
import json
import os
import pathlib
import tempfile
import unittest
from unittest import mock
from typing import Any

import cli
import inputs as inputs_mod
import layers
import sources
import report


class Glue(unittest.TestCase):
    def test_the_held_file_of_the_nightly_and_bare_names_both_parse(self) -> None:
        self.assertEqual(cli.parse_held("Held back (fetch failed): quickshell vicinae\n"), {"quickshell", "vicinae"})
        self.assertEqual(cli.parse_held(""), set())

    def test_a_missing_held_file_means_nothing_was_held(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            ran: list[list[str]] = []

            def run(argv: list[str]) -> str:
                ran.append(argv)
                raise RuntimeError("stop after the held file")

            args = argparse.Namespace(repo=d, host="h", held=os.path.join(d, "nope"), gate_ok="true", out=os.path.join(d, "o"), lock=None)
            with self.assertRaises(RuntimeError):
                cli.report_cmd(args, run)  # the inventory eval is the first call: the missing file did not stop it before
            self.assertEqual(len(ran), 1)

    def test_the_lock_hash_comes_from_the_lock_flag_when_given(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            pathlib.Path(d, "flake.lock").write_text("stubbed copy")
            real = pathlib.Path(d, "real.lock")
            real.write_text("committed")
            seen: list[str] = []

            def run(argv: list[str]) -> str:
                if argv[0] == "nix":
                    return json.dumps([{"meta": {"inputs": {}}}])
                return "abc\n"

            def build(*a: Any, **k: Any) -> dict[str, Any]:
                seen.append(k["lock_sha256"])
                raise RuntimeError("stop")

            for lock, want in ((str(real), "committed"), (None, "stubbed copy")):
                args = argparse.Namespace(repo=d, host="h", held="/nonexistent", gate_ok="true", out=os.path.join(d, "o"), lock=lock)
                with mock.patch.object(report, "build", build), mock.patch.object(cli, "place_all", lambda *a: ([], {})), mock.patch.object(inputs_mod, "inspect", lambda *a: []), mock.patch.object(cli, "gather", lambda *a: ({}, [])):
                    with self.assertRaises(RuntimeError):
                        cli.report_cmd(args, run)
                self.assertEqual(seen[-1], hashlib.sha256(want.encode()).hexdigest())

    def test_input_drvs_come_back_as_store_paths_from_one_call(self) -> None:
        calls: list[list[str]] = []

        def run(argv: list[str]) -> str:
            calls.append(argv)
            body: dict[str, object] = {"inputs": {"drvs": {"bbb-stdenv.drv": {}}}}
            return json.dumps({"derivations": {"aaa-x.drv": body}, "version": 4})

        got = cli.input_drvs(["/nix/store/aaa-x.drv"], run)
        self.assertEqual(got, {"/nix/store/aaa-x.drv": ["/nix/store/bbb-stdenv.drv"]})
        self.assertEqual(len(calls), 1)


class Failing(unittest.TestCase):
    def test_a_failing_derivation_show_leaves_unresolved_rows_not_a_crash(self) -> None:
        def run(argv: list[str]) -> str:
            raise RuntimeError("nix failed")

        meta: dict[str, Any] = {"stdenvs": {"stable": [], "unstable": []}}
        items: list[dict[str, Any]] = [{"name": "x", "pname": "x", "out": "/o/x", "drvPath": "/d/x.drv", "candidates": {}}]
        places, errors = cli.place_all(items, meta, run)
        self.assertEqual(places[0]["layer"], "unresolved")
        self.assertIn("nix failed", errors["x"])


class NoSource(unittest.TestCase):
    def test_a_url_source_and_no_source_read_differently(self) -> None:
        self.assertEqual(cli.no_source({"kind": "none"}), "own package, no upstream")
        self.assertEqual(cli.no_source({"kind": "url", "url": "https://registry.npmjs.org/x"}), "url source, not read")


def _item(name: str, candidates: dict[str, Any], version: str = "1.0") -> dict[str, Any]:
    return {"name": name, "pname": name, "out": "/o/" + name, "drvPath": "/d/" + name + ".drv", "version": version, "candidates": candidates, "srcHint": {"kind": "none"}}


class Vendored(unittest.TestCase):
    def test_a_vendored_result_no_item_consumed_gets_its_own_row(self) -> None:
        # wow-addons is copied by a home module (no item); antigravity-ide is placed as pkgs.unstable.*
        items = [_item("antigravity-ide", {"unstable": {"attr": "pkgs.unstable.antigravity-ide", "out": "/o/antigravity-ide", "version": "1.0"}})]
        places = [layers.place(items[0], {"stdenvs": {"stable": [], "unstable": []}}, [])]
        vend = {"wow-addons": ("2026-01", "2026-02", None, 3), "antigravity-ide": ("1.0", None, "boom", None)}

        def run(argv: list[str]) -> str:
            return json.dumps({"antigravity-ide": "1.0"})

        with mock.patch.object(sources, "vendored", lambda repo: vend), mock.patch.object(sources, "upstream", lambda hint, gh=None: {"version": None, "source": "none", "error": None, "behind": None}):
            facts, extra = cli.gather(items, places, pathlib.Path("."), run)
        by = {r["name"]: r for r in extra}
        self.assertEqual(set(by), {"wow-addons", "antigravity-ide"})
        self.assertEqual((by["wow-addons"]["source"], by["wow-addons"]["layer"], by["wow-addons"]["reason"], by["wow-addons"]["newest"]), ("pkgs/wow-addons", "upstream", "bump failed", "3 behind"))
        self.assertTrue(by["antigravity-ide"]["reason"].startswith("bump failed"))
        self.assertIn("antigravity-ide", facts)

    def test_a_source_answering_garbage_still_writes_the_report(self) -> None:
        item = _item("foo", {"unstable": {"attr": "pkgs.unstable.foo", "out": "/o/foo", "version": "1.0"}})
        inv = [{"meta": {"inputs": {}, "stdenvs": {"stable": [], "unstable": []}}}, item]
        real = sources.upstream

        def run(argv: list[str]) -> str:
            if argv[:2] == ["nix", "eval"] and "inventory.nix" in argv[-1]:
                return json.dumps(inv)
            if argv[0] == "nix":
                return json.dumps({"foo": "1.0"})
            return "abc\n"

        garbage = lambda *a, **k: b'{"not": "a list"}'  # noqa: E731
        with tempfile.TemporaryDirectory() as d:
            pathlib.Path(d, "flake.lock").write_text("lock")
            out = pathlib.Path(d, "out.json")
            args = argparse.Namespace(repo=d, host="h", held=os.path.join(d, "nope"), gate_ok="true", out=str(out), lock=None)
            with mock.patch.object(sources, "vendored", lambda repo: {}), mock.patch.object(sources, "upstream", lambda hint, gh=None: real(hint, gh=gh, fetch=garbage, sleep=lambda s: None)):
                self.assertEqual(cli.report_cmd(args, run), 0)
            doc = json.loads(out.read_text())
        self.assertEqual([r["name"] for r in doc["rows"]], ["foo"])
        self.assertEqual(doc["rows"][0]["error"], "unexpected answer")
