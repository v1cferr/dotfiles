"""home: the report fetched through gh, and the deps line from fake closures."""

import contextlib
import hashlib
import io
import json
import pathlib
import tempfile
import unittest
from typing import Any
from unittest import mock

import cli
import home

H = "a" * 32


def store(name: str) -> str:
    return f"/nix/store/{H}-{name}"


def doc(lock: str = "f" * 64) -> dict[str, Any]:
    row = {"name": "orca", "layer": "unstable", "installed": "1.4.301", "newest": "1.4.302", "reason": "not packaged yet (llm-agents.nix)", "source": "llm-agents.nix", "via": "exact", "attr": "x"}
    return {"version": 1, "made": "2026-12-10T05:37:00+00:00", "commit": "a" * 40, "lock_sha256": lock, "gate_ok": True, "rows": [row], "inputs": []}


class FakeGh:
    """A runner: `runs` are the cache.yml run ids, `have` the ids that kept the artifact."""

    def __init__(self, runs: list[int], have: dict[int, dict[str, Any] | str]) -> None:
        self.runs, self.have = runs, have
        self.calls: list[list[str]] = []

    def __call__(self, argv: list[str]) -> str:
        self.calls.append(argv)
        if argv[0] == "git":
            return "git@github.com:v1cferr/dotfiles.git\n"
        if argv[:3] == ["gh", "run", "list"]:
            return json.dumps([{"databaseId": i} for i in self.runs])
        rid = int(argv[3])
        if rid not in self.have:
            raise RuntimeError("gh failed: no artifact")
        body = self.have[rid]
        pathlib.Path(argv[argv.index("-D") + 1], "outdated.json").write_text(body if isinstance(body, str) else json.dumps(body))
        return ""


def failing(argv: list[str]) -> str:
    raise RuntimeError("gh failed: exit 1")


class Fetch(unittest.TestCase):
    def test_the_newest_run_with_the_artifact_wins(self) -> None:
        gh = FakeGh([3, 2, 1], {2: doc("2" * 64), 1: doc("1" * 64)})
        got = home.fetch_latest(gh, "/repo")
        self.assertEqual(got and got["lock_sha256"], "2" * 64)
        self.assertIn("v1cferr/dotfiles", gh.calls[1])  # -R from the git remote

    def test_every_failure_is_none(self) -> None:
        self.assertIsNone(home.fetch_latest(failing, "/repo"))
        self.assertIsNone(home.fetch_latest(FakeGh([1], {}), "/repo"))
        self.assertIsNone(home.fetch_latest(FakeGh([1], {1: "{not json"}), "/repo"))
        self.assertIsNone(home.fetch_latest(FakeGh([1], {1: "[1]"}), "/repo"))


class Deps(unittest.TestCase):
    def test_three_counts_by_set_difference(self) -> None:
        d = doc()
        d["rows"] = [
            {"name": "orca", "layer": "unstable", "installed": "1.0"},
            {"name": "quickshell", "layer": "upstream", "installed": "9b0"},
            {"name": "firefox", "layer": "stable", "installed": "146"},
        ]
        orca, qs, ff = store("orca-1.0"), store("quickshell-9b0"), store("firefox-146")
        graph = {orca: {orca, store("mesa"), store("glibc")}, qs: {qs, store("qtbase"), store("glibc")}, ff: {ff, store("glibc")}}
        everything = set().union(*graph.values()) | {store("systemd")}

        def closure(roots: list[str]) -> set[str]:
            if roots == ["/run/current-system"]:
                return everything
            return set().union(*(graph[r] for r in roots)) if roots else set()

        text = home.deps_summary(d, closure)
        self.assertEqual(text, "deps: 7 paths · 2 only under unstable packages · 2 only under upstream · rest stable")

    def test_a_layer_with_no_roots_never_calls_closure_with_none(self) -> None:
        d = doc()
        d["rows"] = []
        calls: list[list[str]] = []

        def closure(roots: list[str]) -> set[str]:
            calls.append(roots)
            return {store("a")}

        home.deps_summary(d, closure)
        self.assertEqual(calls, [["/run/current-system"]])


class Cmd(unittest.TestCase):
    def run_cmd(self, argv: list[str], run: Any, env: dict[str, str] | None = None, closure: Any = lambda roots: set()) -> tuple[int, str, str]:
        out, err = io.StringIO(), io.StringIO()
        with mock.patch.dict("os.environ", env or {}, clear=True), contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            rc = cli.main(argv, run=run, closure=closure)
        return rc, out.getvalue(), err.getvalue()

    def test_brief_is_silent_when_gh_fails(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            rc, out, err = self.run_cmd(["--brief", "--repo", d], failing)
        self.assertEqual((rc, out, err), (0, "", ""))

    def test_brief_without_a_repo_is_silent_and_show_says_why(self) -> None:
        self.assertEqual(self.run_cmd(["--brief"], failing), (0, "", ""))
        rc, out, err = self.run_cmd([], failing)
        self.assertEqual((rc, out), (1, ""))
        self.assertEqual(len(err.splitlines()), 1)

    def test_show_says_it_could_not_fetch(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            rc, out, err = self.run_cmd(["show", "--repo", d], failing)
        self.assertEqual((rc, out), (1, ""))
        self.assertIn("could not fetch", err)

    def test_the_repo_comes_from_nh_flake_and_a_lock_mismatch_is_the_first_line(self) -> None:
        with tempfile.TemporaryDirectory() as d:
            pathlib.Path(d, "flake.lock").write_text("local")
            gh = FakeGh([1], {1: doc("f" * 64)})
            rc, out, err = self.run_cmd(["--brief"], gh, {"NH_FLAKE": d})
        want = hashlib.sha256(b"local").hexdigest()[:8]
        self.assertEqual(rc, 0)
        self.assertEqual(out.splitlines()[0], f"report is for lock ffffffff, this checkout has {want}")

    def test_brief_with_nothing_to_say_prints_nothing(self) -> None:
        d = doc()
        d["rows"][0]["reason"] = "ok"
        with tempfile.TemporaryDirectory() as r:
            rc, out, _ = self.run_cmd(["--brief", "--repo", r], FakeGh([1], {1: d}))
        self.assertEqual((rc, out), (0, ""))

    def test_a_malformed_report_never_tracebacks_the_brief(self) -> None:
        with tempfile.TemporaryDirectory() as r:
            rc, out, err = self.run_cmd(["--brief", "--repo", r], FakeGh([1], {1: {"rows": 1}}))
        self.assertEqual((rc, out, err), (0, "", ""))

    def test_a_broken_deps_line_keeps_the_table(self) -> None:
        def broken(roots: list[str]) -> set[str]:
            raise KeyError("installed")

        with tempfile.TemporaryDirectory() as r:
            rc, out, err = self.run_cmd(["--repo", r], FakeGh([1], {1: doc()}), closure=broken)
        self.assertEqual((rc, err), (0, ""))
        self.assertIn("PACKAGE", out)
        self.assertNotIn("deps:", out)

    def test_show_prints_the_table_then_the_deps_line(self) -> None:
        with tempfile.TemporaryDirectory() as r:
            rc, out, _ = self.run_cmd(["--repo", r], FakeGh([1], {1: doc()}))
        self.assertEqual(rc, 0)
        self.assertIn("PACKAGE", out)
        self.assertTrue(out.splitlines()[-1].startswith("deps: "))


if __name__ == "__main__":
    unittest.main()
