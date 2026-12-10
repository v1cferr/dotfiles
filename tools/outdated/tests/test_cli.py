"""cli's glue: the held-back file, and the batched inputDrvs."""

import json
import unittest
from typing import Any

import cli


class Glue(unittest.TestCase):
    def test_the_held_file_of_the_nightly_and_bare_names_both_parse(self) -> None:
        self.assertEqual(cli.parse_held("Held back (fetch failed): quickshell vicinae\n"), {"quickshell", "vicinae"})
        self.assertEqual(cli.parse_held(""), set())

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
