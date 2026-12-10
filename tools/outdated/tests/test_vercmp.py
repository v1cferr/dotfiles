"""vercmp.compare answers like Nix's builtins.compareVersions.

The fixture was generated once with, over every pair in it:
nix eval --json --expr 'map (p: builtins.compareVersions (builtins.elemAt p 0) (builtins.elemAt p 1)) [ [ "1.4.301" "1.4.302" ] ... ]'
"""

import json
import unittest
from pathlib import Path

import vercmp

FIXTURE = Path(__file__).parent / "fixtures" / "compare_versions.json"


class CompareVersions(unittest.TestCase):
    def test_fixture_is_big_enough(self) -> None:
        self.assertGreaterEqual(len(json.loads(FIXTURE.read_text())), 30)

    def test_matches_nix(self) -> None:
        for row in json.loads(FIXTURE.read_text()):
            with self.subTest(a=row["a"], b=row["b"]):
                self.assertEqual(vercmp.compare(row["a"], row["b"]), row["expected"])

    def test_named_cases(self) -> None:
        self.assertEqual(vercmp.compare("1.4.301", "1.4.302"), -1)
        self.assertEqual(vercmp.compare("2.44-57", "2.44-79"), -1)
        self.assertEqual(vercmp.compare("1.4.7-unstable-2026-07-20", "1.4.7"), 1)


if __name__ == "__main__":
    unittest.main()
