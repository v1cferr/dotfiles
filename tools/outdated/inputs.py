"""One row per root flake input: how far its ref moved, and whether a tag, a rev or a hold keeps it."""

from typing import Any, Literal, TypedDict

import sources
from sources import Fetch, GitHub, HttpError, Run


class InputRow(TypedDict):
    name: str
    locked: str
    newest: str | None
    behind: int | None
    pinned: Literal["tag", "rev"] | None
    held: bool
    error: str | None


def _url(original: dict[str, Any]) -> str | None:
    if original.get("type") == "github":
        return f"https://github.com/{original['owner']}/{original['repo']}"
    return original.get("url")


def _pin(original: dict[str, Any], run: Run) -> Literal["tag", "rev"] | None:
    """A rev is a pin; a ref is one only if the remote lists it under refs/tags/, not refs/heads/."""
    if original.get("rev"):
        return "rev"
    ref, url = original.get("ref"), _url(original)
    if not ref or not url:
        return None
    for line in run(["git", "ls-remote", url, ref]).splitlines():
        if line.split("\t")[-1] == f"refs/tags/{ref}":
            return "tag"
    return None


def _row(name: str, node: dict[str, Any], held: bool, run: Run, gh: GitHub) -> InputRow:
    locked, original = node["locked"], node["original"]
    row: InputRow = {
        "name": name,
        "locked": str(locked.get("rev", ""))[:7],
        "newest": None,
        "behind": None,
        "pinned": None,
        "held": held,
        "error": None,
    }
    if name in sources.PRIVATE:
        row["error"] = sources.PRIVATE[name]
        return row
    if held:  # its forge failed in the run: no point asking it again
        return row
    try:
        row["pinned"] = _pin(original, run)
        if original.get("type") != "github":
            if row["pinned"] is None:
                row["error"] = "not a GitHub input"  # nothing was measured: not an all-clear
            return row
        owner, repo = original["owner"], original["repo"]
        if row["pinned"] == "tag":
            newest = gh.newest(owner, repo)
            row["newest"], row["error"] = newest["version"], newest["error"]
        elif row["pinned"] is None:
            sha, ahead = gh.commits_since(owner, repo, locked["rev"], original.get("ref", "HEAD"))
            row["newest"], row["behind"] = sha, ahead
    except (HttpError, ValueError, KeyError) as e:
        row["error"] = str(e)
    except Exception as e:  # a git that is missing or a remote that is down must not end the report
        row["error"] = f"{type(e).__name__}: {e}"
    return row


def inspect(
    lock: dict[str, Any],
    held: set[str],
    *,
    fetch: Fetch = sources.default_fetch,
    run: Run = sources.default_run,
) -> list[InputRow]:
    gh = GitHub(fetch)
    return [_row(name, node, name in held, run, gh) for name, node in sorted(lock.items())]
