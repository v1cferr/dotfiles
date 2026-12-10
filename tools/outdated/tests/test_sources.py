"""sources: the newest version per source, with the network and the shell faked."""

import json
import unittest
from pathlib import Path

import sources
from sources import HttpError


class FakeFetch:
    def __init__(self, answers: dict[str, bytes | Exception]) -> None:
        self.answers = answers
        self.calls: list[tuple[str, bytes | None]] = []

    def __call__(self, url: str, data: bytes | None = None, headers: dict[str, str] | None = None) -> bytes:
        self.calls.append((url, data))
        for prefix, answer in self.answers.items():
            if url.startswith(prefix):
                if isinstance(answer, Exception):
                    raise answer
                return answer
        raise AssertionError(f"unexpected fetch {url}")


def graphql(**repos: dict[str, object]) -> bytes:
    return json.dumps({"data": repos}).encode()


class Upstream(unittest.TestCase):
    def test_github_latest_release(self) -> None:
        f = FakeFetch({"https://api.github.com/graphql": graphql(r0={"latestRelease": {"tagName": "v1.4.302"}, "refs": {"nodes": []}})})
        n = sources.upstream({"kind": "github", "owner": "stablyai", "repo": "orca"}, fetch=f)
        self.assertEqual((n["version"], n["source"], n["error"]), ("1.4.302", "github", None))

    def test_release_tag_prefix_is_dropped(self) -> None:
        self.assertEqual(sources.normalize("rust-v0.174.0"), "0.174.0")
        f = FakeFetch({"https://api.github.com/graphql": graphql(r0={"latestRelease": {"tagName": "rust-v0.174.0"}})})
        self.assertEqual(sources.upstream({"kind": "github", "owner": "openai", "repo": "codex"}, fetch=f)["version"], "0.174.0")

    def test_no_release_falls_back_to_the_newest_tag(self) -> None:
        f = FakeFetch({"https://api.github.com/graphql": graphql(r0={"latestRelease": None, "refs": {"nodes": [{"name": "v2.0"}]}})})
        self.assertEqual(sources.upstream({"kind": "github", "owner": "a", "repo": "b"}, fetch=f)["version"], "2.0")

    def test_http_error_is_reported_not_raised(self) -> None:
        f = FakeFetch({"https://api.github.com/graphql": HttpError("HTTP 502")})
        n = sources.upstream({"kind": "github", "owner": "a", "repo": "b"}, fetch=f)
        self.assertEqual((n["version"], n["error"]), (None, "HTTP 502"))

    def test_batches_of_50_and_a_cache(self) -> None:
        f = FakeFetch({"https://api.github.com/graphql": graphql()})
        gh = sources.GitHub(f)
        gh.prefetch([("o", f"r{i}") for i in range(120)])
        self.assertEqual(len(f.calls), 3)
        gh.prefetch([("o", "r1")])
        gh.newest("o", "r1")
        self.assertEqual(len(f.calls), 3)

    def test_rev_pinned_counts_commits_since(self) -> None:
        compare = json.dumps({"ahead_by": 40, "commits": [{"sha": "a" * 40}, {"sha": "b1c2d3e4f5" + "0" * 30}]}).encode()
        f = FakeFetch({"https://api.github.com/repos/deveworld/btop/compare/76530c8...HEAD": compare})
        n = sources.upstream({"kind": "github", "owner": "deveworld", "repo": "btop", "rev": "76530c8"}, fetch=f)
        self.assertEqual((n["version"], n["behind"], n["source"]), ("b1c2d3e", 40, "github"))

    def test_private_repo_is_a_stub(self) -> None:
        n = sources.upstream({"kind": "github", "owner": "v1cferr", "repo": "duo-streak-daemon"}, fetch=FakeFetch({}))
        self.assertEqual((n["version"], n["error"]), (None, "private, CI stub"))

    def test_gitlab_release_then_tags(self) -> None:
        f = FakeFetch(
            {
                "https://gitlab.com/api/v4/projects/g%2Fp/releases": b"[]",
                "https://gitlab.com/api/v4/projects/g%2Fp/repository/tags": b'[{"name": "v3.1"}]',
            }
        )
        n = sources.upstream({"kind": "gitlab", "owner": "g", "repo": "p"}, fetch=f)
        self.assertEqual((n["version"], n["source"]), ("3.1", "gitlab"))

    def test_repology_is_last_marked_weak_and_waits(self) -> None:
        rows = json.dumps([{"version": "1.0", "status": "outdated"}, {"version": "1.2", "status": "newest"}]).encode()
        slept: list[float] = []
        f = FakeFetch({"https://repology.org/api/v1/project/foo": rows})
        n = sources.upstream({"kind": "url", "url": "x", "name": "foo"}, fetch=f, sleep=slept.append)
        self.assertEqual((n["version"], n["source"]), ("1.2", "repology"))
        self.assertEqual(slept, [1])

    def test_nothing_to_ask_is_none(self) -> None:
        self.assertEqual(sources.upstream({"kind": "none"}, fetch=FakeFetch({}))["source"], "none")


class Evals(unittest.TestCase):
    def test_channel_versions_is_one_nix_eval(self) -> None:
        calls: list[list[str]] = []

        def run(argv: list[str]) -> str:
            calls.append(argv)
            return '{"hyprland": "0.57.1", "gone": null}'

        got = sources.channel_versions(["hyprland", "gone"], "nixos-unstable", run=run)
        self.assertEqual(got, {"hyprland": "0.57.1", "gone": None})
        self.assertEqual(len(calls), 1)
        self.assertIn("github:NixOS/nixpkgs/nixos-unstable", calls[0][calls[0].index("--expr") + 1])

    def test_llm_agents_versions(self) -> None:
        got = sources.llm_agents_versions(["orca"], run=lambda argv: '{"orca": "1.4.302"}')
        self.assertEqual(got, {"orca": "1.4.302"})

    def test_vendored_keeps_error_rows_and_behind(self) -> None:
        out = (
            '{"name":"codex","current":"0.1.0","latest":"0.2.0"}\n'
            "noise\n"
            '{"name":"zapfast","current":"1","latest":null,"error":"upstream unreachable"}\n'
            '{"name":"wow-addons","current":"5 add-ons","latest":"5 add-ons, 2 newer","behind":2,"error":"1 not checked"}\n'
        )
        got = sources.vendored(Path("/repo"), run=lambda argv: out)
        self.assertEqual(got["codex"], ("0.1.0", "0.2.0", None, None))
        self.assertEqual(got["zapfast"], ("1", None, "upstream unreachable", None))
        self.assertEqual(got["wow-addons"][2:], ("1 not checked", 2))

    def test_runner_keeps_stdout_on_a_failing_exit(self) -> None:
        got = sources.run_keeping_stdout(["sh", "-c", "echo '{\"name\":\"a\"}'; exit 1"])
        self.assertEqual(got.strip(), '{"name":"a"}')

    def test_timeout_keeps_the_partial_output(self) -> None:
        got = sources.run_keeping_stdout(["sh", "-c", "echo partial; sleep 10"], timeout=1)
        self.assertIn("partial", got)

    def test_nix_gets_a_longer_leash_than_git(self) -> None:
        self.assertGreater(sources._limit(["nix", "run"]), sources._limit(["git", "ls-remote"]))
        self.assertEqual(sources._limit(["gh", "run", "list"]), sources.GH_TIMEOUT)
        self.assertLess(sources.GH_TIMEOUT, sources.NIX_TIMEOUT)

    def test_a_gitlab_or_repology_body_of_the_wrong_shape_is_an_error_not_a_crash(self) -> None:
        odd = FakeFetch({"https://gitlab.com/api/v4/projects/a%2Fb/releases?per_page=1": b'[{"nope": 1}]', "https://repology.org/api/v1/project/x": b'{"a": 1}'})
        self.assertEqual(sources.upstream({"kind": "gitlab", "owner": "a", "repo": "b"}, fetch=odd)["error"], "unexpected answer")
        self.assertEqual(sources.upstream({"name": "x"}, fetch=odd, sleep=lambda s: None)["error"], "unexpected answer")

    def test_graphql_top_level_error_is_surfaced(self) -> None:
        f = FakeFetch({"https://api.github.com/graphql": json.dumps({"errors": [{"message": "Bad credentials"}]}).encode()})
        n = sources.upstream({"kind": "github", "owner": "a", "repo": "b"}, fetch=f)
        self.assertEqual(n["error"], "Bad credentials")


if __name__ == "__main__":
    unittest.main()
