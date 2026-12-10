"""Why a declared package is behind: the spec's reasons, checked in its order, the first match wins."""

from typing import TypedDict

import vercmp

BEHIND = {"lock behind", "waiting on channel", "bump failed", "not packaged yet"}
STABLE = "stable (26.11) by design"
LLM_AGENTS = "llm-agents.nix"


class Row(TypedDict):
    """One declared package with everything the reason is picked from (and what the report prints)."""

    name: str
    layer: str  # upstream | unstable | stable | unresolved
    via: str  # exact | wrapper | override | name | none
    source: str
    attr: str | None
    installed: str
    held: bool  # its input could not be fetched in the run
    pinned: str | None  # override | tag | rev
    head: str | None  # the attribute's version at the current head of its source (nixos-unstable, llm-agents main)
    master: str | None  # the same at nixpkgs master
    upstream: str | None  # the upstream's newest release or tag, or a vendored bump's `latest`
    upstream_source: str  # github | gitlab | repology | vendored | none
    behind: int | None  # commits (an input or a rev) or add-ons (a multi-entry bump) behind
    vendored: bool
    error: str | None  # a version source that failed or is not reachable
    reason: str
    newest: str


def newer(old: str, new: str | None) -> bool:
    return bool(old) and new is not None and new != "" and vercmp.compare(old, new) < 0


def pick(row: Row) -> str:
    reason = _pick(row)
    # Weaker evidence is only worth a word when it makes a claim: the row is behind.
    weak = [w for w, on in (("by name", row["via"] == "name"), ("repology", row["upstream_source"] == "repology" and reason == "not packaged yet")) if on]
    if weak and reason in BEHIND:
        return f"{reason} ({', '.join(weak)})"
    return reason


def _pick(row: Row) -> str:
    if row["layer"] == "stable":
        return STABLE
    if row["layer"] == "unresolved":
        return f"unresolved ({row['error']})" if row["error"] else "unresolved"
    if row["held"]:
        return "held back"
    if row["pinned"]:
        return f"pinned ({row['pinned']}, {row['error']})" if row["error"] else f"pinned ({row['pinned']})"
    installed = row["installed"]
    if newer(installed, row["head"]) or (row["source"].startswith("inputs.") and (row["behind"] or 0) > 0):
        return "lock behind"
    if row["source"] != LLM_AGENTS and newer(row["head"] or installed, row["master"]):
        return "waiting on channel"
    if row["vendored"]:
        if row["behind"]:
            return "bump failed"
        if row["upstream"] is None and row["error"]:
            return f"bump failed ({row['error']})"
        if row["behind"] is None and newer(installed, row["upstream"]):
            return "bump failed"
    elif newer(installed, row["upstream"]):
        return "not packaged yet"
    if row["error"] and row["upstream"] is None:
        return f"unknown ({row['error']})"
    return "ok"


def show_newest(row: Row) -> str:
    """The NEWEST column: what the reason compares against, or a count when only a count is known."""
    if row["layer"] in ("stable", "unresolved"):
        return "-"
    if row["behind"]:
        return f"{row['behind']} behind" if row["vendored"] else f"+{row['behind']} commits"
    installed = row["installed"]
    for v in (row["head"], row["master"], row["upstream"]):
        if v and newer(installed, v):
            return v
    up = row["upstream"]
    return up if up and installed and vercmp.compare(installed, up) == 0 else "-"
