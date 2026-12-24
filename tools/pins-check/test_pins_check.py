"""The alarm rules, against a real HTTP server on loopback and a fake `gh api`."""

import contextlib
import datetime as dt
import io
import json
import tempfile
import threading
import unittest
import zipfile
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any
from unittest import mock

import pins_check as pc

NOW = dt.datetime(2026, 12, 24, 17, 0, tzinfo=dt.timezone.utc)
HITS: dict[str, int] = {}
SEEN: list[dict[str, str]] = []


class Origin(BaseHTTPRequestHandler):
    """/404 answers 404; /404,206 answers 404, then 206; /html a web page; /slow never in time."""

    def do_GET(self) -> None:
        SEEN.append(dict(self.headers))
        n = HITS[self.path] = HITS.get(self.path, 0) + 1
        want = self.path.strip("/").split(",")
        code = want[min(n, len(want)) - 1]
        if code == "slow":
            threading.Event().wait(1)
            return
        self.send_response(200 if code == "html" else int(code))
        self.send_header("Content-Type", "text/html" if code == "html" else "application/gzip")
        self.end_headers()

    def log_message(self, format: str, *args: Any) -> None:
        pass


def zipped(doc: dict[str, Any]) -> bytes:
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        z.writestr("doc.json", json.dumps(doc))
    return buf.getvalue()


def report(error: str | None, installed: str = "1", reason: str = "bump failed (x)") -> dict[str, Any]:
    return {"rows": [{"name": "app", "source": "pkgs/app", "installed": installed, "error": error, "reason": reason}]}


class FakeGitHub:
    """Artifacts as (name, age in days, document), and whether pkgs/app was touched since."""

    def __init__(self, artifacts: list[tuple[str, float, dict[str, Any]]], touched: bool = False, fork: bool = False) -> None:
        self.artifacts, self.touched, self.fork = artifacts, touched, fork

    def __call__(self, path: str) -> bytes:
        if "/commits?" in path:
            return b'[{"sha": "x"}]' if self.touched else b"[]"
        if path.endswith("/zip"):
            return zipped(self.artifacts[int(path.split("/")[-2])][2])
        name = path.split("name=")[1].split("&")[0]
        run = {"head_branch": "main", "repository_id": 1, "head_repository_id": 2 if self.fork else 1}
        return json.dumps({"artifacts": [
            {"id": i, "expired": False, "created_at": (NOW - dt.timedelta(days=age)).strftime("%Y-%m-%dT%H:%M:%SZ"), "workflow_run": run}
            for i, (n, age, _) in enumerate(self.artifacts) if n == name
        ]}).encode()


OK = report(None, reason="ok")
FAILED = report("implausible version: ")


class PinsCheck(unittest.TestCase):
    def setUp(self) -> None:
        HITS.clear()
        SEEN.clear()
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Origin)
        self.base = f"http://127.0.0.1:{self.server.server_port}"
        threading.Thread(target=self.server.serve_forever, daemon=True).start()
        self.addCleanup(self.server.server_close)
        self.addCleanup(self.server.shutdown)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.repo = Path(tmp.name)

    def run_check(self, answer: str, github: FakeGitHub | None = None) -> tuple[int, str]:
        (self.repo / "pkgs/app").mkdir(parents=True, exist_ok=True)
        (self.repo / "pkgs/app/source.json").write_text(json.dumps({"url": f"{self.base}/{answer}"}))
        argv = ["--repo", str(self.repo), "--retry-wait", "0", "--out", str(self.repo / "pins.json")]
        out = io.StringIO()
        with contextlib.redirect_stdout(out), mock.patch.dict("os.environ", {}, clear=True):
            code = pc.main(argv + (["--slug", "o/r"] if github else []), api=github or FakeGitHub([]), now=NOW)
        return code, out.getvalue()

    def test_an_answer_is_fine(self) -> None:
        for answer in ("200", "206"):
            self.assertEqual(self.run_check(answer)[0], 0)

    def test_gone_twice_is_an_alarm(self) -> None:
        for answer in ("404", "410"):
            code, out = self.run_check(answer)
            self.assertEqual(code, 2)
            self.assertIn(f"app: the pinned URL is gone (HTTP {answer} twice)", out)
            self.assertEqual(HITS[f"/{answer}"], 2)

    def test_gone_once_is_not(self) -> None:
        for answer in ("404,206", "404,503", "503,404"):
            self.assertEqual(self.run_check(answer)[0], 0, answer)

    def test_a_blip_is_not_an_alarm(self) -> None:
        for answer in ("500", "503", "429", "403", "html"):
            code, out = self.run_check(answer)
            self.assertEqual(code, 0, answer)
            self.assertIn("- unclear app", out)
            self.assertEqual(json.loads((self.repo / "pins.json").read_text())["unclear"], {"app": f"{self.base}/{answer}"})

    def test_a_timeout_or_a_refused_connection_is_unclear(self) -> None:
        self.assertEqual(pc.probe(f"{self.base}/slow", timeout=0.2).state, "unclear")
        self.assertEqual(pc.probe("http://127.0.0.1:1/x").state, "unclear")

    def test_the_request_is_plain_and_says_nothing_about_me(self) -> None:
        with mock.patch.dict("os.environ", {"GH_TOKEN": "secret"}):
            pc.probe(f"{self.base}/206")
        self.assertEqual({k: v for k, v in SEEN[0].items() if k not in ("Host", "Connection", "Accept-Encoding")}, {"User-Agent": "nix-pins-check/1"})

    def test_a_url_unclear_three_nights_in_a_row(self) -> None:
        same = {"unclear": {"app": f"{self.base}/503"}}
        nightly = ("outdated", 0.1, OK)
        self.assertEqual(self.run_check("503", FakeGitHub([nightly, ("pins", 1, same), ("pins", 2, same)]))[0], 2)
        self.assertEqual(self.run_check("503", FakeGitHub([nightly, ("pins", 1, same)]))[0], 0)
        self.assertEqual(self.run_check("503", FakeGitHub([nightly, ("pins", 1, {"unclear": {}}), ("pins", 2, same)]))[0], 0)
        other = {"unclear": {"app": "https://example.org/the-old-version"}}
        self.assertEqual(self.run_check("503", FakeGitHub([nightly, ("pins", 1, same), ("pins", 2, other)]))[0], 0)
        # An earlier run of today is tonight, not another night.
        self.assertEqual(self.run_check("503", FakeGitHub([nightly, ("pins", 0.1, same), ("pins", 1, same)]))[0], 0)

    def test_a_bump_failing_three_nights_in_a_row(self) -> None:
        def nights(*docs: dict[str, Any]) -> list[tuple[str, float, dict[str, Any]]]:
            return [("outdated", i + 0.1, d) for i, d in enumerate(docs)]

        code, out = self.run_check("206", FakeGitHub(nights(FAILED, FAILED, FAILED)))
        self.assertEqual(code, 2)
        self.assertIn("app: its bump failed 3 nights in a row (implausible version: )", out)
        self.assertEqual(self.run_check("206", FakeGitHub(nights(FAILED, FAILED)))[0], 0)
        self.assertEqual(self.run_check("206", FakeGitHub(nights(FAILED, OK, FAILED)))[0], 0)
        self.assertEqual(self.run_check("206", FakeGitHub(nights(OK, FAILED, FAILED, FAILED)))[0], 0)
        # Upstream releasing between the bump and the report: behind every night, but moving.
        moving = [report(None, installed=v) for v in "321"]
        self.assertEqual(self.run_check("206", FakeGitHub(nights(*moving)))[0], 0)
        # Fixed after the last report: the next nightly judges it.
        self.assertEqual(self.run_check("206", FakeGitHub(nights(FAILED, FAILED, FAILED), touched=True))[0], 0)

    def test_runs_of_one_day_are_one_night(self) -> None:
        same_day = [("outdated", age, FAILED) for age in (0.1, 0.2, 0.3)]
        self.assertEqual(self.run_check("206", FakeGitHub(same_day))[0], 0)

    def test_no_report_is_an_alarm_and_a_fork_leaves_none(self) -> None:
        self.assertIn("no outdated report", self.run_check("206", FakeGitHub([("outdated", 9, OK)]))[1])
        self.assertEqual(self.run_check("206", FakeGitHub([("outdated", 0.1, OK)], fork=True))[0], 2)

    def test_every_kind_of_pin_is_read(self) -> None:
        (self.repo / "pkgs/packs").mkdir(parents=True)
        (self.repo / "pkgs/packs/sources.json").write_text('{"a": {"url": "https://x/a"}, "b": {"url": "https://x/b"}}')
        self.assertEqual(pc.pins(self.repo), {"packs/a": "https://x/a", "packs/b": "https://x/b"})


if __name__ == "__main__":
    unittest.main()
