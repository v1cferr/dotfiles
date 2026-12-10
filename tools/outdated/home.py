"""The home side of outdated: the newest nightly report, and the deps line (docs/notes/repo/outdated.md)."""

import json
import re
import tempfile
from pathlib import Path
from typing import Any, Callable

from sources import Run

WORKFLOW = "cache.yml"
ARTIFACT = "outdated"
RUNS = 5  # newest completed runs to try: a run that died before the report has no artifact


def _slug(url: str) -> str:
    m = re.search(r"github\.com[:/]([^/]+/[^/]+?)(?:\.git)?/?$", url.strip())
    if not m:
        raise ValueError(f"not a GitHub remote: {url.strip()}")
    return m.group(1)


def fetch_latest(run: Run, repo: str) -> dict[str, Any] | None:
    """The report of the newest cache.yml run that kept the artifact; None on ANY failure (gh, parse)."""
    try:
        slug = _slug(run(["git", "-C", repo, "remote", "get-url", "origin"]))
        listed = json.loads(run(["gh", "run", "list", "-R", slug, "--workflow", WORKFLOW, "--status", "completed", "-L", str(RUNS), "--json", "databaseId"]))
        for entry in listed:
            with tempfile.TemporaryDirectory() as tmp:
                try:
                    run(["gh", "run", "download", str(entry["databaseId"]), "-R", slug, "-n", ARTIFACT, "-D", tmp])
                except RuntimeError:
                    continue  # expired or never uploaded: the next older run
                doc = json.loads((Path(tmp) / "outdated.json").read_text())
                return doc if isinstance(doc, dict) else None
    except (RuntimeError, ValueError, KeyError, TypeError, OSError):
        return None  # json.JSONDecodeError is a ValueError
    return None


def _roots(doc: dict[str, Any], layer: str, paths: set[str]) -> list[str]:
    """Store paths of the current system that ARE a declared package of the layer (name-version)."""
    names = {f"{r['name']}-{r['installed']}" if r["installed"] else r["name"] for r in doc["rows"] if r["layer"] == layer}
    return sorted(p for p in paths if any(p[44:] == n or p[44:].startswith(n + "-") for n in names))  # /nix/store/<32>-


def deps_summary(doc: dict[str, Any], closure: Callable[[list[str]], set[str]]) -> str:
    """One line: the closure of the current system split by what pulls it, by set difference.

    `closure(roots)` is the `nix path-info -r` of the roots. The roots of a layer are the system's store
    paths that are declared packages of that layer; the stable layer also takes the unplaced ones.
    """
    everything = closure(["/run/current-system"])

    def sub(roots: list[str]) -> set[str]:
        return closure(roots) if roots else set()  # `nix path-info -r` with no installable means `.`
    unstable = sub(_roots(doc, "unstable", everything))
    upstream = sub(_roots(doc, "upstream", everything))
    stable = sub(_roots(doc, "stable", everything) + _roots(doc, "unresolved", everything))
    only_unstable = unstable - upstream - stable
    only_upstream = upstream - unstable - stable
    return f"deps: {len(everything)} paths · {len(only_unstable)} only under unstable packages · {len(only_upstream)} only under upstream · rest stable"
