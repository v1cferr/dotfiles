"""report.build and render: every item a row, behind first, errors shown and never fatal."""

import unittest
from typing import Any

import report
from inputs import InputRow
from layers import Placement


def item(pname: str, version: str = "1.0") -> dict[str, Any]:
    return {"name": pname, "pname": pname, "out": "/o/" + pname, "version": version, "candidates": {}, "srcHint": {"kind": "none"}}


def place(layer: str, source: str = "x", via: str = "exact") -> Placement:
    return {"layer": layer, "via": via, "source": source, "attr": None}  # type: ignore[typeddict-item]


def doc(gate_ok: bool = True) -> dict[str, Any]:
    inv = [{"meta": {}}, item("zed"), item("orca", "1.4.301"), item("git"), item("btop"), item("ghost"), item("hypr", "0.57")]
    pls = [place("stable"), place("unstable", "llm-agents.nix"), place("stable"), place("upstream", "override", "override"), place("unresolved", via="none"), place("unstable", "nixpkgs-unstable")]
    facts: dict[str, report.Facts] = {
        "orca": {"head": "1.4.301", "upstream": "1.4.302", "upstream_source": "github"},
        "hypr": {"head": "0.57", "error": "no release or tag"},
    }
    inputs: list[InputRow] = [
        {"name": "quickshell", "locked": "9b0f339", "newest": None, "behind": None, "pinned": None, "held": True, "error": None}
    ]
    return report.build(inv, pls, facts, inputs, gate_ok=gate_ok, lock_sha256="f" * 64, commit="a" * 40, made="2026-12-10T05:37:00+00:00")


class Build(unittest.TestCase):
    def test_every_item_is_a_row_and_every_input_too(self) -> None:
        d = doc()
        self.assertEqual((len(d["rows"]), len(d["inputs"]), d["version"]), (6, 1, 1))

    def test_the_reasons_land_on_the_rows(self) -> None:
        by = {r["name"]: r for r in doc()["rows"]}
        self.assertEqual(by["orca"]["reason"], "not packaged yet")
        self.assertEqual(by["orca"]["newest"], "1.4.302")
        self.assertEqual(by["btop"]["reason"], "pinned (override)")
        self.assertEqual(by["ghost"]["reason"], "unresolved")
        self.assertEqual(by["hypr"]["reason"], "unknown (no release or tag)")


class Render(unittest.TestCase):
    def test_the_day_to_day_table_hides_stable_by_design_and_says_how_many(self) -> None:
        text = report.render(doc(), only_alarms=False, local_lock_sha256=None, show_stable=False)
        rows = [ln for ln in text.splitlines() if ln.startswith("stable")]
        self.assertEqual(rows, [])
        self.assertIn("(2 stable by design hidden: outdated --all)", text)
        everything = report.render(doc(), only_alarms=False, local_lock_sha256=None)
        self.assertEqual(len([ln for ln in everything.splitlines() if ln.startswith("stable")]), 2)

    def test_a_failed_gate_says_so_first(self) -> None:
        text = report.render(doc(gate_ok=False), only_alarms=False, local_lock_sha256=None)
        self.assertTrue(text.startswith("not pushed: gate failed"))

    def test_rows_are_sorted_behind_pinned_unresolved_ok_stable(self) -> None:
        lines = report.render(doc(), only_alarms=False, local_lock_sha256=None).splitlines()
        order = [ln for ln in lines if ln.startswith(("unstable", "upstream", "stable", "input", "unresolved"))]
        reasons = [ln.split("  ")[-1].strip() for ln in order]
        self.assertEqual(set(reasons[:2]), {"held back (fetch failed)", "not packaged yet"})
        self.assertEqual(reasons[2], "pinned (override)")
        self.assertEqual({reasons[3], reasons[4]}, {"unresolved", "unknown (no release or tag)"})
        self.assertTrue(reasons[-1].startswith("stable"))

    def test_only_alarms_is_one_line_per_behind_package(self) -> None:
        text = report.render(doc(), only_alarms=True, local_lock_sha256=None)
        self.assertEqual(text, "orca 1.4.301 -> 1.4.302: not packaged yet\nquickshell 9b0f339 -> -: held back (fetch failed)")

    def test_a_held_input_is_an_alarm_and_a_repology_guess_is_not(self) -> None:
        d = doc()
        d["rows"].append({**d["rows"][1], "name": "guess", "reason": "not packaged yet (repology)"})
        text = report.render(d, only_alarms=True, local_lock_sha256=None)
        self.assertIn("quickshell 9b0f339 -> -: held back (fetch failed)", text)
        self.assertNotIn("guess", text)

    def test_the_installed_version_is_the_candidate_with_the_items_path(self) -> None:
        it = item("azure-mcp", "")
        it["out"] = "/o/mine"
        it["candidates"] = {
            "stable": {"attr": "pkgs.azure-mcp", "out": "/o/nixpkgs", "version": "3.0.0-beta.33"},
            "vendored": {"attr": "pkgs.azure-mcp", "out": "/o/mine", "version": "3.0.0-beta.35"},
        }
        pl: Placement = {"layer": "upstream", "via": "exact", "source": "pkgs/azure-mcp", "attr": "pkgs.azure-mcp"}
        d = report.build([{"meta": {}}, it], [pl], {}, [], gate_ok=True, lock_sha256="f" * 64, commit="a" * 40)
        self.assertEqual(d["rows"][0]["installed"], "3.0.0-beta.35")

    def test_a_version_less_vendored_candidate_does_not_borrow_the_nixpkgs_one(self) -> None:
        it = item("notify", "")
        it["out"] = "/o/mine"
        it["candidates"] = {
            "stable": {"attr": "pkgs.notify", "out": "/o/nixpkgs", "version": "1.0.7"},
            "vendored": {"attr": "pkgs.notify", "out": "/o/mine", "version": ""},
        }
        pl: Placement = {"layer": "upstream", "via": "exact", "source": "pkgs/notify", "attr": "pkgs.notify"}
        d = report.build([{"meta": {}}, it], [pl], {}, [], gate_ok=True, lock_sha256="f" * 64, commit="a" * 40)
        self.assertEqual(d["rows"][0]["installed"], "")

    def test_a_held_input_already_carried_by_a_package_row_is_one_alarm_line(self) -> None:
        d = doc()
        d["rows"].append({**d["rows"][1], "name": "quickshell-wrapped", "source": "inputs.quickshell", "layer": "upstream", "reason": "held back"})
        text = report.render(d, only_alarms=True, local_lock_sha256=None)
        self.assertEqual(text.count("quickshell"), 1)
        self.assertNotIn("quickshell 9b0f339", text)

    def test_a_different_local_lock_is_called_out(self) -> None:
        text = report.render(doc(), only_alarms=False, local_lock_sha256="0" * 64)
        self.assertEqual(text.splitlines()[0], "report is for lock ffffffff, this checkout has 00000000")

    def test_the_lock_mismatch_comes_before_the_gate_line_and_also_in_brief(self) -> None:
        for only_alarms in (False, True):
            text = report.render(doc(gate_ok=False), only_alarms=only_alarms, local_lock_sha256="0" * 64)
            self.assertEqual(text.splitlines()[0], "report is for lock ffffffff, this checkout has 00000000")
            self.assertTrue(text.splitlines()[1].startswith("not pushed"))

    def test_a_matching_local_lock_adds_nothing(self) -> None:
        text = report.render(doc(), only_alarms=True, local_lock_sha256="f" * 64)
        self.assertNotIn("report is for lock", text)

    def test_the_markdown_table_is_aligned(self) -> None:
        lines = report.markdown(doc()).splitlines()
        table = [ln for ln in lines if ln.startswith("|")]
        self.assertEqual(len({len(ln) for ln in table}), 1)


class InstalledVersion(unittest.TestCase):
    def test_the_installed_version_is_the_items_not_the_chosen_attributes(self) -> None:
        it = {**item("cc", "20.1.3"), "candidates": {"x": {"attr": "pkgs.unstable.llm-agents.cc", "out": "/o/other", "version": "21.0.0"}}}
        pl: Placement = {"layer": "unstable", "via": "name", "source": "llm-agents.nix", "attr": "pkgs.unstable.llm-agents.cc"}
        self.assertEqual(report._installed(it, pl), "20.1.3")
