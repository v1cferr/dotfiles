"""inputs.inspect: pins told apart by asking the remote, holds, and commits behind."""

import json
import unittest
from typing import Callable

import inputs
from sources import HttpError


def node(original: dict[str, str], rev: str = "a" * 40) -> dict[str, dict[str, str]]:
    return {"locked": {"rev": rev, "type": "github"}, "original": {"type": "github", **original}}


class Fetch:
    def __init__(self, ahead: int = 0, error: Exception | None = None) -> None:
        self.ahead, self.error = ahead, error
        self.urls: list[str] = []

    def __call__(self, url: str, data: bytes | None = None, headers: dict[str, str] | None = None) -> bytes:
        self.urls.append(url)
        if self.error:
            raise self.error
        if "graphql" in url:
            return json.dumps({"data": {"r0": {"latestRelease": {"tagName": "v1.1.0"}}}}).encode()
        return json.dumps({"ahead_by": self.ahead, "commits": [{"sha": "c" * 40}] if self.ahead else []}).encode()


def run_with(table: dict[str, str]) -> Callable[[list[str]], str]:
    def run(argv: list[str]) -> str:
        return table[argv[-1]]

    return run


class Inspect(unittest.TestCase):
    def test_a_tag_ref_is_pinned_and_gets_the_newest_tag(self) -> None:
        lock = {"orca-git-sync": node({"owner": "v1cferr", "repo": "orca-git-sync", "ref": "v1.0.0"})}
        run = run_with({"v1.0.0": "abc\trefs/tags/v1.0.0\n"})
        (row,) = inputs.inspect(lock, set(), fetch=Fetch(), run=run)
        self.assertEqual((row["pinned"], row["newest"], row["behind"]), ("tag", "1.1.0", None))

    def test_a_branch_ref_is_not_a_pin(self) -> None:
        lock = {"stylix": node({"owner": "nix-community", "repo": "stylix", "ref": "release-26.11"})}
        run = run_with({"release-26.11": "abc\trefs/heads/release-26.11\n"})
        f = Fetch(ahead=3)
        (row,) = inputs.inspect(lock, set(), fetch=f, run=run)
        self.assertEqual((row["pinned"], row["behind"]), (None, 3))
        self.assertTrue(f.urls[0].endswith("...release-26.11"))

    def test_a_non_github_input_that_measured_nothing_is_not_ok(self) -> None:
        lock = {"quickshell": {"locked": {"rev": "9b0f339b"}, "original": {"type": "git", "url": "https://x/y"}}}
        (row,) = inputs.inspect(lock, set(), fetch=Fetch(), run=lambda argv: "")
        self.assertEqual(row["error"], "not a GitHub input")

    def test_held_input_is_marked_and_not_asked(self) -> None:
        lock = {"quickshell": {"locked": {"rev": "9b0f339b"}, "original": {"type": "git", "url": "https://git.outfoxxed.me/quickshell/quickshell"}}}

        def boom(argv: list[str]) -> str:
            raise AssertionError("the network was touched")

        (row,) = inputs.inspect(lock, {"quickshell"}, fetch=Fetch(), run=boom)
        self.assertTrue(row["held"])
        self.assertEqual(row["locked"], "9b0f339")

    def test_twelve_commits_behind(self) -> None:
        lock = {"zap-bridge": node({"owner": "v1cferr", "repo": "zap-bridge"})}
        (row,) = inputs.inspect(lock, set(), fetch=Fetch(ahead=12), run=run_with({}))
        self.assertEqual((row["behind"], row["pinned"], row["held"]), (12, None, False))

    def test_private_input_is_a_stub(self) -> None:
        lock = {"duo-streak-daemon": {"locked": {"rev": "1e8ae03"}, "original": {"type": "git", "url": "ssh://git@github.com/v1cferr/duo-streak-daemon.git"}}}
        (row,) = inputs.inspect(lock, set(), fetch=Fetch(), run=run_with({}))
        self.assertEqual(row["error"], "private, CI stub")

    def test_a_failing_remote_is_an_error_not_a_crash(self) -> None:
        lock = {"a": node({"owner": "o", "repo": "r"}), "b": node({"owner": "o", "repo": "s"})}
        rows = inputs.inspect(lock, set(), fetch=Fetch(error=HttpError("HTTP 502")), run=run_with({}))
        self.assertEqual([r["error"] for r in rows], ["HTTP 502", "HTTP 502"])


if __name__ == "__main__":
    unittest.main()
