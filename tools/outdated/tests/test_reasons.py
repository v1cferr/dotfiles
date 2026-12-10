"""reasons.pick: the spec's order, the first match wins."""

import unittest

import reasons
from reasons import Row


def row(**kw: object) -> Row:
    base: Row = {
        "name": "p", "layer": "unstable", "via": "exact", "source": "llm-agents.nix", "attr": None,
        "installed": "1.4.301", "held": False, "pinned": None, "head": None, "master": None,
        "upstream": None, "upstream_source": "none", "behind": None, "vendored": False, "error": None,
        "reason": "", "newest": "",
    }
    base.update(kw)  # type: ignore[typeddict-item]
    return base


class Pick(unittest.TestCase):
    def test_the_lock_is_behind_the_head_of_its_source(self) -> None:
        r = row(installed="1.4.294", head="1.4.301", upstream="1.4.302")
        self.assertEqual(reasons.pick(r), "lock behind")

    def test_a_release_no_nix_source_has_is_not_packaged_yet(self) -> None:
        r = row(head="1.4.301", upstream="1.4.302")
        self.assertEqual(reasons.pick(r), "not packaged yet")

    def test_master_ahead_of_the_channel_is_waiting_on_it(self) -> None:
        r = row(source="nixpkgs-unstable", installed="2.0", head="2.0", master="2.1", upstream="2.1")
        self.assertEqual(reasons.pick(r), "waiting on channel")

    def test_llm_agents_never_waits_on_a_channel(self) -> None:
        r = row(installed="2.0", head="2.0", master="2.1")
        self.assertEqual(reasons.pick(r), "ok")

    def test_a_vendored_row_older_than_its_latest_is_a_failed_bump(self) -> None:
        r = row(layer="upstream", source="pkgs/x", vendored=True, installed="1.0", upstream="1.1")
        self.assertEqual(reasons.pick(r), "bump failed")

    def test_a_vendored_error_without_latest_keeps_the_error(self) -> None:
        r = row(layer="upstream", source="pkgs/x", vendored=True, error="implausible version")
        self.assertEqual(reasons.pick(r), "bump failed (implausible version)")

    def test_a_count_of_add_ons_is_not_compared(self) -> None:
        r = row(layer="upstream", source="pkgs/x", vendored=True, installed="40 add-ons", upstream="2", behind=3)
        self.assertEqual(reasons.pick(r), "bump failed")
        self.assertEqual(reasons.show_newest(r), "3 behind")

    def test_held_back_beats_pinned(self) -> None:
        self.assertEqual(reasons.pick(row(held=True, pinned="tag")), "held back")

    def test_pinned_beats_a_newer_upstream(self) -> None:
        self.assertEqual(reasons.pick(row(pinned="override", upstream="9")), "pinned (override)")
        self.assertEqual(reasons.pick(row(pinned="rev", error="HTTP 404")), "pinned (rev, HTTP 404)")

    def test_stable_is_by_design(self) -> None:
        self.assertEqual(reasons.pick(row(layer="stable", upstream="99")), "stable (26.11) by design")

    def test_a_name_match_is_noted_only_when_behind(self) -> None:
        self.assertEqual(reasons.pick(row(via="name", upstream="1.4.302")), "not packaged yet (by name)")
        self.assertEqual(reasons.pick(row(via="name", upstream="1.4.301")), "ok")

    def test_an_unreachable_source_is_unknown(self) -> None:
        self.assertEqual(reasons.pick(row(error="private, CI stub")), "unknown (private, CI stub)")

    def test_newest_is_a_dash_unless_upstream_is_newer_or_equal(self) -> None:
        self.assertEqual(reasons.show_newest(row(installed="0.3.2", upstream="0.3.1")), "-")
        self.assertEqual(reasons.show_newest(row(installed="0.6.0", upstream="push")), "-")
        self.assertEqual(reasons.show_newest(row(installed="1.0", upstream="1.0")), "1.0")

    def test_repology_is_noted_on_not_packaged_only(self) -> None:
        r = row(upstream="2", installed="1", upstream_source="repology")
        self.assertEqual(reasons.pick(r), "not packaged yet (repology)")

    def test_an_unresolved_row_keeps_its_error(self) -> None:
        r = row(layer="unresolved", error="nix derivation show failed: x")
        self.assertEqual(reasons.pick(r), "unresolved (nix derivation show failed: x)")

    def test_an_input_that_moved_is_a_lock_behind(self) -> None:
        r = row(layer="upstream", source="inputs.zed", installed="abc1234", behind=12)
        self.assertEqual(reasons.pick(r), "lock behind")
        self.assertEqual(reasons.show_newest(r), "+12 commits")
