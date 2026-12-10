"""The saved slice of inventory.nix's output keeps every key the report reads."""

import json
import unittest
from pathlib import Path

FIXTURE = Path(__file__).parent / "fixtures" / "inventory.json"
ITEM_KEYS = {"name", "pname", "version", "out", "drvPath", "from", "srcHint", "candidates"}
CANDIDATE_KEYS = {"attr", "out", "drvPath", "version"}
SRC_KINDS = {"github", "gitlab", "url", "none"}
SLOTS = {"vendored", "input", "override", "llmAgents", "unstable", "stable"}


class InventoryShape(unittest.TestCase):
    def setUp(self):
        data = json.loads(FIXTURE.read_text())
        self.meta = data[0]["meta"]
        self.items = data[1:]

    def test_meta_item(self):
        self.assertEqual(set(self.meta), {"stdenvs", "vendoredNames", "inputs"})
        self.assertEqual(set(self.meta["stdenvs"]), {"stable", "unstable"})
        for drvs in self.meta["stdenvs"].values():
            self.assertTrue(drvs and all(d.endswith(".drv") for d in drvs))
        self.assertIn("codex", self.meta["vendoredNames"])
        for node in self.meta["inputs"].values():
            self.assertLessEqual({"locked", "original"}, set(node))

    def test_vendored_slot(self):
        codex = next(i for i in self.items if i["pname"] == "codex")
        self.assertEqual(codex["candidates"]["vendored"]["attr"], "pkgs.codex")

    def test_every_item_has_every_key(self):
        for item in self.items:
            self.assertGreaterEqual(set(item), ITEM_KEYS, item["name"])
            self.assertIn(item["srcHint"]["kind"], SRC_KINDS)
            self.assertTrue(item["from"] == "system" or item["from"].startswith("home:"))

    def test_candidates_are_well_formed(self):
        for item in self.items:
            groups = [item["candidates"]] + [v["candidates"] for v in item.get("via", [])]
            for group in groups:
                self.assertLessEqual(set(group), SLOTS)
                for cand in group.values():
                    self.assertEqual(set(cand), CANDIDATE_KEYS)

    def test_orca_wrapper_resolves_to_llm_agents(self):
        orca = next(i for i in self.items if i["name"] == "orca-synced")
        via = orca["via"][0]
        self.assertEqual(via["pname"], "orca")
        self.assertEqual(via["out"], via["candidates"]["llmAgents"]["out"])
        self.assertIn("stable", via["candidates"])


if __name__ == "__main__":
    unittest.main()
