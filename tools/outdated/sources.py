"""Where the newest version of a package comes from, one fetcher per source, all injectable."""

import json
import os
import re
import subprocess
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path
from typing import Any, Callable, Literal, TypedDict

import vercmp

Source = Literal["nixos-unstable", "master", "llm-agents", "github", "gitlab", "repology", "vendored", "none"]
USER_AGENT = "v1cferr-dotfiles-outdated (+https://github.com/v1cferr/dotfiles)"
PRIVATE = {"duo-streak-daemon": "private, CI stub"}
SYSTEM = "x86_64-linux"
GIT_TIMEOUT = 60
NIX_TIMEOUT = 900
GH_TIMEOUT = 30


class Newest(TypedDict):
    version: str | None
    source: Source
    error: str | None
    behind: int | None


class HttpError(Exception):
    """A non-2xx answer; its text is what lands in Newest.error."""


Fetch = Callable[[str, bytes | None, dict[str, str] | None], bytes]
Run = Callable[[list[str]], str]


def default_fetch(url: str, data: bytes | None = None, headers: dict[str, str] | None = None) -> bytes:
    h = {"User-Agent": USER_AGENT, **(headers or {})}
    token = os.environ.get("GH_TOKEN")
    if token and urllib.parse.urlparse(url).hostname == "api.github.com":
        h["Authorization"] = f"Bearer {token}"
    req = urllib.request.Request(url, data=data, headers=h)
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return bytes(r.read())
    except urllib.error.HTTPError as e:
        raise HttpError(f"HTTP {e.code}") from e
    except (urllib.error.URLError, TimeoutError, OSError) as e:
        raise HttpError(str(getattr(e, "reason", e))) from e


def _limit(argv: list[str]) -> int:
    """A git or gh probe is short; nix eval and `nix run` may build or curl for minutes."""
    return {"git": GIT_TIMEOUT, "gh": GH_TIMEOUT}.get(argv[0], NIX_TIMEOUT)


def _exec(argv: list[str], timeout: float | None = None) -> subprocess.CompletedProcess[str]:
    env = {**os.environ, "GIT_TERMINAL_PROMPT": "0"}
    return subprocess.run(argv, capture_output=True, text=True, timeout=timeout or _limit(argv), env=env)


def default_run(argv: list[str]) -> str:
    try:
        r = _exec(argv)
    except subprocess.TimeoutExpired as e:
        raise RuntimeError(f"{argv[0]} timed out after {e.timeout:g}s") from e
    if r.returncode:
        raise RuntimeError(f"{argv[0]} failed: {r.stderr.strip()[-300:]}")
    return r.stdout


def run_keeping_stdout(argv: list[str], timeout: float | None = None) -> str:
    """Like default_run, but a non-zero exit or a timeout still returns what was printed (status to stderr)."""
    try:
        r = _exec(argv, timeout)
    except subprocess.TimeoutExpired as e:
        partial = e.stdout.decode(errors="replace") if isinstance(e.stdout, bytes) else (e.stdout or "")
        print(f"outdated: {argv[0]} timed out after {e.timeout:g}s, kept its partial output", file=sys.stderr)
        return partial
    if r.returncode:
        print(f"outdated: {argv[0]} exited {r.returncode}: {r.stderr.strip()[-300:]}", file=sys.stderr)
    return r.stdout


def normalize(tag: str) -> str:
    """`rust-v0.174.0` and `v1.4.302` are the versions 0.174.0 and 1.4.302; no digit leaves it alone."""
    return re.sub(r"^[^0-9]*", "", tag) or tag


def _empty(source: Source = "none", version: str | None = None, error: str | None = None, behind: int | None = None) -> Newest:
    return {"version": version, "source": source, "error": error, "behind": behind}


class GitHub:
    """GitHub through GraphQL in batches of 50 (GH_TOKEN), one answer per repo cached for the run."""

    BATCH = 50

    def __init__(self, fetch: Fetch = default_fetch) -> None:
        self.fetch = fetch
        self.cache: dict[tuple[str, str], Newest] = {}

    def prefetch(self, repos: list[tuple[str, str]]) -> None:
        todo = sorted({r for r in repos if r not in self.cache})
        for start in range(0, len(todo), self.BATCH):
            self._batch(todo[start:start + self.BATCH])

    def _batch(self, repos: list[tuple[str, str]]) -> None:
        fields = (
            "latestRelease { tagName } "
            "refs(refPrefix: \"refs/tags/\", first: 1, orderBy: {field: TAG_COMMIT_DATE, direction: DESC}) { nodes { name } }"
        )
        body = " ".join(
            f"r{i}: repository(owner: {json.dumps(o)}, name: {json.dumps(n)}) {{ {fields} }}" for i, (o, n) in enumerate(repos)
        )
        try:
            raw = self.fetch(
                "https://api.github.com/graphql",
                json.dumps({"query": "{ " + body + " }"}).encode(),
                {"Content-Type": "application/json"},
            )
            answer = json.loads(raw)
            if not isinstance(answer, dict):
                raise ValueError("unexpected answer")
            data = answer.get("data") or {}
            problem = ((answer.get("errors") or [{}])[0]).get("message") or "not found"
        except (HttpError, ValueError) as e:
            for r in repos:
                self.cache[r] = _empty(error=str(e))
            return
        for i, r in enumerate(repos):
            repo = data.get(f"r{i}")
            if not repo:
                self.cache[r] = _empty(error=problem)
                continue
            tag = (repo.get("latestRelease") or {}).get("tagName")
            if not tag:
                nodes = (repo.get("refs") or {}).get("nodes") or []
                tag = nodes[0]["name"] if nodes else None
            self.cache[r] = _empty("github", normalize(tag)) if tag else _empty(error="no release or tag")

    def newest(self, owner: str, repo: str) -> Newest:
        if (owner, repo) not in self.cache:
            self.prefetch([(owner, repo)])
        return self.cache[(owner, repo)]

    def commits_since(self, owner: str, repo: str, base: str, head: str = "HEAD") -> tuple[str | None, int]:
        """(short sha of head, commits head has that base lacks) through the compare API."""
        url = f"https://api.github.com/repos/{owner}/{repo}/compare/{base}...{head}"
        data = json.loads(self.fetch(url, None, {"Accept": "application/vnd.github+json"}))
        commits = data.get("commits") or []
        sha = commits[-1]["sha"][:7] if commits else base[:7]
        return sha, int(data["ahead_by"])


def _gitlab(owner: str, repo: str, fetch: Fetch) -> Newest:
    project = urllib.parse.quote(f"{owner}/{repo}", safe="")
    base = f"https://gitlab.com/api/v4/projects/{project}"
    try:
        for path, key in (("releases?per_page=1", "tag_name"), ("repository/tags?per_page=1", "name")):
            rows = json.loads(fetch(f"{base}/{path}", None, None))
            if rows:
                return _empty("gitlab", normalize(rows[0][key]))
    except (HttpError, ValueError) as e:
        return _empty(error=str(e))
    except (KeyError, TypeError, IndexError):
        return _empty(error="unexpected answer")
    return _empty(error="no release or tag")


def _repology(name: str, fetch: Fetch, sleep: Callable[[float], None]) -> Newest:
    sleep(1)  # Repology asks for at most one request a second
    try:
        rows = json.loads(fetch(f"https://repology.org/api/v1/project/{urllib.parse.quote(name)}", None, None))
    except (HttpError, ValueError) as e:
        return _empty("repology", error=str(e))
    if not isinstance(rows, list) or not all(isinstance(r, dict) and isinstance(r.get("version"), str) for r in rows):
        return _empty("repology", error="unexpected answer")
    versions = [r["version"] for r in rows if r.get("status") == "newest"] or [r["version"] for r in rows]
    if not versions:
        return _empty(error="unknown to repology")
    best = versions[0]
    for v in versions[1:]:
        if vercmp.compare(v, best) > 0:
            best = v
    return _empty("repology", best)


def upstream(
    hint: dict[str, Any],
    *,
    gh: GitHub | None = None,
    fetch: Fetch = default_fetch,
    sleep: Callable[[float], None] = time.sleep,
) -> Newest:
    """The upstream's newest release or tag, from the srcHint the inventory gives each package."""
    gh = gh or GitHub(fetch)
    kind = hint.get("kind")
    if hint.get("repo") in PRIVATE:
        return _empty(error=PRIVATE[hint["repo"]])
    if kind == "github":
        if hint.get("rev"):
            try:
                sha, ahead = gh.commits_since(hint["owner"], hint["repo"], hint["rev"])
            except (HttpError, ValueError, KeyError) as e:
                return _empty(error=str(e))
            return _empty("github", sha, behind=ahead)
        return gh.newest(hint["owner"], hint["repo"])
    if kind == "gitlab":
        return _gitlab(hint["owner"], hint["repo"], fetch)
    if hint.get("name"):
        return _repology(hint["name"], fetch, sleep)
    return _empty()


def _versions_expr(attrs: list[str], flake: str, prefix: list[str]) -> list[str]:
    """One nix eval of `.version` for every attr, each behind its own tryEval, as JSON."""
    expr = (
        "let\n"
        f"  root = (builtins.getFlake \"{flake}\"){''.join('.' + p for p in prefix)};\n"
        "  walk = s: k: if s != null && builtins.isAttrs s && s ? ${k} then s.${k} else null;\n"
        "  ver = a: let r = builtins.tryEval (let v = (builtins.foldl' walk root (builtins.filter builtins.isString (builtins.split \"[.]\" a))).version or null;\n"
        "    in builtins.seq v v); in if r.success then r.value else null;\n"
        f"in builtins.listToAttrs (map (a: {{ name = a; value = ver a; }}) [ {' '.join(json.dumps(a) for a in attrs)} ])"
    )
    return ["nix", "eval", "--json", "--impure", "--expr", expr]


def _eval_versions(attrs: list[str], flake: str, prefix: list[str], run: Run) -> dict[str, str | None]:
    if not attrs:
        return {}
    out: dict[str, Any] = json.loads(run(_versions_expr(attrs, flake, prefix)))
    return {a: (out.get(a) if isinstance(out.get(a), str) else None) for a in attrs}


def channel_versions(attrs: list[str], ref: str, *, run: Run = default_run) -> dict[str, str | None]:
    """`pkgs.<attr>.version` at the head of a nixpkgs ref (nixos-unstable, master); None when it fails."""
    return _eval_versions(attrs, f"github:NixOS/nixpkgs/{ref}", ["legacyPackages", SYSTEM], run)


def llm_agents_versions(names: list[str], *, run: Run = default_run) -> dict[str, str | None]:
    """The version of each package at the head of llm-agents.nix's main."""
    return _eval_versions(names, "github:numtide/llm-agents.nix", ["packages", SYSTEM], run)


def vendored(repo: Path, *, run: Run = run_keeping_stdout) -> dict[str, tuple[str, str | None, str | None, int | None]]:
    """name -> (current, latest, error, behind) from `vendored-bump --check`.

    A bump that could not answer keeps its row (latest None, error set); `behind` is only set by the
    multi-entry bumps (wow-addons, horizon-shaders). Lines that are not JSON are noise and skipped.
    """
    out = run(["nix", "run", f"{repo}#vendored-bump", "--", "--check", str(repo)])
    found: dict[str, tuple[str, str | None, str | None, int | None]] = {}
    for line in out.splitlines():
        try:
            row = json.loads(line)
        except ValueError:
            continue
        if isinstance(row, dict) and "name" in row:
            found[row["name"]] = (row.get("current", ""), row.get("latest"), row.get("error"), row.get("behind"))
    return found
