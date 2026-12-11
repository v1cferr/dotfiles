"""outdated.json (the document the nightly publishes) and its text and markdown renderings."""

import datetime
from typing import Any, NotRequired, TypedDict

import reasons
from inputs import InputRow
from layers import Placement
from reasons import BEHIND, Row


class Facts(TypedDict):
    """What the sources said about one package; every key is optional."""

    head: NotRequired[str | None]
    master: NotRequired[str | None]
    upstream: NotRequired[str | None]
    upstream_source: NotRequired[str]
    behind: NotRequired[int | None]
    vendored: NotRequired[bool]
    error: NotRequired[str | None]
    installed: NotRequired[str]


RANK = {"behind": 0, "pinned": 1, "unresolved": 2, "ok": 3, "stable": 4}
LAYER_ORDER = {"unstable": 0, "upstream": 1, "stable": 2, "unresolved": 3, "input": 4}


def _installed(item: dict[str, Any], place: Placement) -> str:
    """The version of the candidate that IS the item (or what it wraps), told apart by store path."""
    outs = {item["out"], *(v["out"] for v in item.get("via") or [])}
    groups = [item.get("candidates") or {}, *((v.get("candidates") or {}) for v in item.get("via") or [])]
    cands = [c for g in groups for c in g.values()]
    for c in cands:  # a version-less candidate (a script package) still IS the item: no borrowing
        if c["out"] in outs:
            return str(c.get("version") or item.get("version") or "")
    if place["via"] == "name" and not item.get("version"):  # name-only evidence: the attribute it chose
        for c in cands:
            if c["attr"] == place["attr"] and c.get("version"):
                return str(c["version"])
    return str(item.get("version") or "")


def _row(item: dict[str, Any], place: Placement, facts: Facts, inputs: dict[str, InputRow]) -> Row:
    inp = inputs.get(place["source"].split(".")[1]) if place["source"].startswith("inputs.") else None
    behind = facts.get("behind")
    upstream = facts.get("upstream")
    pinned = "override" if place["via"] == "override" else None
    if inp:
        pinned = pinned or inp["pinned"]
        behind = inp["behind"] if behind is None else behind
        upstream = upstream or inp["newest"] if inp["pinned"] == "tag" else upstream
    row: Row = {
        "name": item["pname"],
        "layer": place["layer"],
        "via": place["via"],
        "source": place["source"],
        "attr": place["attr"],
        "installed": facts.get("installed") or _installed(item, place),
        "held": bool(inp and inp["held"]),
        "pinned": pinned,
        "head": facts.get("head"),
        "master": facts.get("master"),
        "upstream": upstream,
        "upstream_source": facts.get("upstream_source", "none"),
        "behind": behind,
        "vendored": bool(facts.get("vendored")),
        "error": facts.get("error") or (inp["error"] if inp else None),
        "reason": "",
        "newest": "",
    }
    row["reason"] = reasons.pick(row)
    row["newest"] = reasons.show_newest(row)
    return row


def vendored_row(name: str, current: str, latest: str | None, error: str | None, behind: int | None) -> Row:
    """A vendored bump's check result no declared item consumed (a pack a home module copies, or a package placed elsewhere)."""
    row: Row = {
        "name": name,
        "layer": "upstream",
        "via": "exact",
        "source": f"pkgs/{name}",
        "attr": None,
        "installed": current,
        "held": False,
        "pinned": None,
        "head": None,
        "master": None,
        "upstream": latest,
        "upstream_source": "vendored",
        "behind": behind,
        "vendored": True,
        "error": error,
        "reason": "",
        "newest": "",
    }
    row["reason"] = reasons.pick(row)
    row["newest"] = reasons.show_newest(row)
    return row


def build(
    inventory: list[dict[str, Any]],
    placements: list[Placement],
    newest: dict[str, Facts],
    inputs: list[InputRow],
    *,
    gate_ok: bool,
    lock_sha256: str,
    commit: str,
    made: str | None = None,
    extra: list[Row] | None = None,
) -> dict[str, Any]:
    """`inventory` is the inventory.nix list (the meta item first); `placements` follows its items."""
    items = inventory[1:]
    by_input = {i["name"]: i for i in inputs}
    rows = [_row(it, pl, newest.get(it["name"], {}), by_input) for it, pl in zip(items, placements, strict=True)]
    rows += extra or []
    return {
        "version": 1,
        "made": made or datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
        "commit": commit,
        "lock_sha256": lock_sha256,
        "gate_ok": gate_ok,
        "rows": rows,
        "inputs": list(inputs),
    }


def _group(reason: str) -> str:
    if reason in BEHIND or reason.split(" (")[0] in BEHIND or reason.startswith("held back"):
        return "behind"
    if reason.startswith("pinned"):
        return "pinned"
    if reason.startswith(("unresolved", "unknown")):
        return "unresolved"
    return "stable" if reason.startswith("stable") else "ok"


def _input_line(i: InputRow) -> tuple[str, str, str, str, str]:
    if i["error"]:
        reason, newest = f"unknown ({i['error']})", "-"
    elif i["held"]:
        reason, newest = "held back (fetch failed)", "-"
    elif i["pinned"]:
        reason, newest = f"pinned ({i['pinned']})", i["newest"] or "-"
    elif i["behind"]:
        reason, newest = "lock behind", f"+{i['behind']} commits"
    else:
        reason, newest = "ok", i["newest"] or "-"
    return "input", i["name"], i["locked"], newest, reason


def _table(doc: dict[str, Any]) -> list[tuple[str, str, str, str, str]]:
    packages = [(r["layer"], r["name"], r["installed"] or "-", r["newest"], r["reason"]) for r in doc["rows"]]
    lines = packages + [_input_line(i) for i in doc["inputs"]]
    return sorted(lines, key=lambda ln: (RANK[_group(ln[4])], LAYER_ORDER.get(ln[0], 9), ln[1]))


def _counts(doc: dict[str, Any]) -> str:
    groups = [_group(r["reason"]) for r in doc["rows"]]
    return f"{groups.count('behind')} behind, {groups.count('pinned')} pinned, {groups.count('unresolved')} unresolved"


def render(doc: dict[str, Any], *, only_alarms: bool, local_lock_sha256: str | None, show_stable: bool = True) -> str:
    out: list[str] = []
    if local_lock_sha256 and local_lock_sha256 != doc["lock_sha256"]:  # first: it says whether the report applies at all
        out.append(f"report is for lock {doc['lock_sha256'][:8]}, this checkout has {local_lock_sha256[:8]}")
    if not doc["gate_ok"]:
        out.append("not pushed: gate failed, main keeps the old lock")
    if only_alarms:
        covered = {r["source"].split(".")[1] for r in doc["rows"] if r["source"].startswith("inputs.") and _group(r["reason"]) == "behind"}
        for layer, name, installed, newest, reason in _table(doc):
            if layer == "input" and name in covered:
                continue  # a package row already carries it
            weak = "repology" in reason  # a guess never wakes anyone
            held = layer == "input" and reason.startswith("held back")
            if held or (layer in ("unstable", "upstream") and _group(reason) == "behind" and not weak):
                out.append(f"{name} {installed} -> {newest}: {reason}")
        return "\n".join(out)
    out.append(f"lock {doc['lock_sha256'][:8]} · report {doc['made']} · commit {doc['commit'][:8]} · {_counts(doc)}")
    rows = _table(doc)
    # stable (26.11) by design never asks for anything: the day-to-day table leaves those rows out
    hidden = 0 if show_stable else sum(1 for r in rows if r[0] == "stable")
    rows = rows if show_stable else [r for r in rows if r[0] != "stable"]
    table = [("LAYER", "PACKAGE", "INSTALLED", "NEWEST", "REASON"), *rows]
    widths = [max(len(r[c]) for r in table) for c in range(5)]
    out += ["  ".join(cell.ljust(w) for cell, w in zip(r, widths)).rstrip() for r in table]
    tail = f" ({hidden} stable by design hidden: outdated --all)" if hidden else ""
    out.append(f"{len(doc['rows'])} declared packages{tail}, {len(doc['inputs'])} flake inputs")
    return "\n".join(out)


def markdown(doc: dict[str, Any]) -> str:
    """The job summary: the same table, as an aligned markdown one."""
    head = [] if doc["gate_ok"] else ["**not pushed: gate failed**, main keeps the old lock", ""]
    table = [("Layer", "Package", "Installed", "Newest", "Reason"), *_table(doc)]
    table = [tuple(c.replace("|", "\\|") for c in r) for r in table]  # type: ignore[misc]
    widths = [max(len(r[c]) for r in table) for c in range(5)]

    def line(r: tuple[str, ...]) -> str:
        return "| " + " | ".join(c.ljust(w) for c, w in zip(r, widths)) + " |"

    sep = "| " + " | ".join("-" * w for w in widths) + " |"
    return "\n".join([*head, f"lock {doc['lock_sha256'][:8]} · {_counts(doc)}", "", line(table[0]), sep, *map(line, table[1:])])
