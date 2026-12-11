"""layers.place proves a declared package's layer by path equality, in the spec's order."""

import json
import unittest
from pathlib import Path
from typing import Any

import layers

FIXTURE = Path(__file__).parent / "fixtures" / "inventory.json"


def cand(attr: str, out: str, version: str = "1") -> dict[str, Any]:
    return {"attr": attr, "out": out, "drvPath": out + ".drv", "version": version}


class Place(unittest.TestCase):
    def setUp(self) -> None:
        data = json.loads(FIXTURE.read_text())
        self.meta: dict[str, Any] = data[0]["meta"]
        self.items = {i["pname"]: i for i in data[1:]}

    def test_orca_is_unstable_by_llm_agents(self) -> None:
        p = layers.place(self.items["orca-synced"], self.meta, [])
        self.assertEqual(p["layer"], "unstable")
        self.assertEqual(p["via"], "wrapper")
        self.assertEqual(p["source"], "llm-agents.nix")
        self.assertEqual(p["attr"], "pkgs.unstable.llm-agents.orca")

    def test_btop_is_an_override_in_upstream(self) -> None:
        p = layers.place(self.items["btop"], self.meta, [])
        self.assertEqual((p["layer"], p["via"]), ("upstream", "override"))

    def test_vendored_beats_the_unstable_stdenv(self) -> None:
        item = self.items["codex"]
        zap = {**item, "pname": "zapfast", "candidates": {"vendored": item["candidates"]["vendored"]}}
        drvs = [self.meta["stdenvs"]["unstable"][0]]
        p = layers.place(zap, self.meta, drvs)
        self.assertEqual((p["layer"], p["via"]), ("upstream", "exact"))
        self.assertEqual(p["source"], "pkgs/zapfast")

    def test_codex_vendored_wins_over_llm_agents_input(self) -> None:
        p = layers.place(self.items["codex"], self.meta, [])
        self.assertEqual((p["layer"], p["via"]), ("upstream", "exact"))

    def test_git_is_stable(self) -> None:
        p = layers.place(self.items["git"], self.meta, [])
        self.assertEqual((p["layer"], p["via"], p["attr"]), ("stable", "exact", "pkgs.git"))

    def test_unstable_slot_is_unstable(self) -> None:
        item = {"pname": "x", "out": "/o/x", "candidates": {"unstable": cand("pkgs.unstable.x", "/o/x")}}
        p = layers.place(item, self.meta, [])
        self.assertEqual((p["layer"], p["via"]), ("unstable", "exact"))

    def test_input_slot_is_upstream(self) -> None:
        item = {"pname": "x", "out": "/o/x", "candidates": {"input": cand("inputs.foo.packages.x86_64-linux.x", "/o/x")}}
        p = layers.place(item, self.meta, [])
        self.assertEqual((p["layer"], p["source"]), ("upstream", "inputs.foo"))

    def test_an_input_that_re_exports_nixpkgs_is_the_nixpkgs_layer(self) -> None:
        item = {
            "pname": "uv",
            "out": "/o/uv",
            "candidates": {
                "input": cand("inputs.git-hooks.packages.x86_64-linux.uv", "/o/uv"),
                "unstable": cand("pkgs.unstable.uv", "/o/uv"),
                "stable": cand("pkgs.uv", "/o/other"),
            },
        }
        p = layers.place(item, self.meta, [])
        self.assertEqual((p["layer"], p["source"]), ("unstable", "nixpkgs-unstable"))

    def test_name_match_without_path_is_weaker(self) -> None:
        item = {"pname": "x", "version": "1", "out": "/o/mine", "candidates": {"stable": cand("pkgs.x", "/o/theirs")}}
        p = layers.place(item, self.meta, [])
        self.assertEqual((p["layer"], p["via"]), ("stable", "name"))

    def test_a_version_less_script_is_not_the_package_it_is_named_after(self) -> None:
        # my own `fastfetch` script (no version) beside nixpkgs' fastfetch 2.71.0
        item = {"pname": "fastfetch", "version": "", "out": "/o/script", "candidates": {"stable": cand("pkgs.fastfetch", "/o/ff", "2.71.0")}}
        p = layers.place(item, {"stdenvs": {"stable": ["/d/s"], "unstable": []}}, ["/d/s"])
        self.assertEqual((p["layer"], p["via"], p["attr"]), ("stable", "wrapper", None))

    def test_name_collision_does_not_beat_the_via_path(self) -> None:
        item = {
            "pname": "orca-w",
            "out": "/o/w",
            "candidates": {},
            "via": [
                {
                    "pname": "orca",
                    "out": "/o/real",
                    "candidates": {
                        "stable": cand("pkgs.orca", "/o/gnome"),
                        "llmAgents": cand("pkgs.unstable.llm-agents.orca", "/o/real"),
                    },
                }
            ],
        }
        p = layers.place(item, self.meta, [])
        self.assertEqual((p["layer"], p["via"]), ("unstable", "wrapper"))

    def test_stable_stdenv_override_sharing_an_unstable_name(self) -> None:
        item: dict[str, Any] = {"pname": "x", "version": "1", "out": "/o/mine", "candidates": {"unstable": cand("pkgs.unstable.x", "/o/u")}}
        p = layers.place(item, self.meta, [self.meta["stdenvs"]["stable"][0]])
        self.assertEqual((p["layer"], p["via"], p["attr"]), ("stable", "wrapper", None))
        item["candidates"]["stable"] = cand("pkgs.x", "/o/s")
        p = layers.place(item, self.meta, [self.meta["stdenvs"]["stable"][0]])
        self.assertEqual((p["layer"], p["via"]), ("stable", "name"))

    def test_wrapper_takes_the_stdenv_of_its_inputs(self) -> None:
        drvs = ["/nix/store/other.drv", self.meta["stdenvs"]["unstable"][0]]
        p = layers.place(self.items["zen-beta-guarded"], self.meta, drvs)
        self.assertEqual((p["layer"], p["via"], p["attr"]), ("unstable", "wrapper", None))
        drvs = [self.meta["stdenvs"]["stable"][0]]
        p = layers.place(self.items["zen-beta-guarded"], self.meta, drvs)
        self.assertEqual((p["layer"], p["via"]), ("stable", "wrapper"))

    def test_nothing_matching_is_unresolved(self) -> None:
        p = layers.place(self.items["quickshell-wrapped"], self.meta, ["/nix/store/other.drv"])
        self.assertEqual(p["layer"], "unresolved")
        self.assertIsNone(p["attr"])


class SameLayerSlots(unittest.TestCase):
    def test_a_name_match_prefers_the_slot_whose_version_is_the_installed_one(self) -> None:
        # ccusage: unstable.ccusage.overrideAttrs, with llm-agents' ccusage ahead in slot order
        item: dict[str, Any] = {
            "name": "ccusage", "pname": "ccusage", "out": "/o/mine", "version": "20.1.3",
            "candidates": {"llmAgents": cand("pkgs.unstable.llm-agents.ccusage", "/o/llm", "21.0.0"), "unstable": cand("pkgs.unstable.ccusage", "/o/unst", "20.1.3")},
        }
        meta = {"stdenvs": {"stable": [], "unstable": ["/d/u"]}}
        p = layers.place(item, meta, ["/d/u"])
        self.assertEqual((p["via"], p["attr"], p["source"]), ("name", "pkgs.unstable.ccusage", "nixpkgs-unstable"))


if __name__ == "__main__":
    unittest.main()
