"""Which layer a declared package comes from, proven by store-path equality in the spec's order."""

from typing import Any, Literal, TypedDict

Layer = Literal["upstream", "unstable", "stable", "unresolved"]
Via = Literal["exact", "wrapper", "override", "name", "none"]


class Placement(TypedDict):
    layer: Layer
    via: Via
    source: str
    attr: str | None


# Slot order is the spec's: pkgs is the overlaid fixpoint and would claim the rest as stable.
SLOTS: list[tuple[str, Layer]] = [
    ("vendored", "upstream"),
    ("input", "upstream"),
    ("override", "upstream"),
    ("llmAgents", "unstable"),
    ("unstable", "unstable"),
    ("stable", "stable"),
]
LLM_AGENTS = "inputs.llm-agents."


def _source(slot: str, attr: str, pname: str) -> str:
    if slot == "vendored":
        return f"pkgs/{pname}"
    if slot == "input":
        return ".".join(attr.split(".")[:2])
    return {
        "override": "override",
        "llmAgents": "llm-agents.nix",
        "unstable": "nixpkgs-unstable",
        "stable": "nixpkgs",
    }[slot]


def _slots(cands: dict[str, Any]) -> list[tuple[str, Layer, dict[str, Any]]]:
    found = []
    # An input that merely re-exports a nixpkgs package (git-hooks follows nixpkgs) is not a source.
    reexported = {cands[k]["out"] for k in ("stable", "unstable") if cands.get(k)}
    for slot, layer in SLOTS:
        c = cands.get(slot)
        if not c:
            continue
        # The input that is llm-agents' own package is the llmAgents slot, not a package of mine.
        if slot == "input" and c["attr"].startswith(LLM_AGENTS):
            continue
        if slot == "input" and c["out"] in reexported:
            continue
        found.append((slot, layer, c))
    return found


def _exact(cands: dict[str, Any], out: str, pname: str, wrapped: bool) -> Placement | None:
    for slot, layer, c in _slots(cands):
        if c["out"] == out:
            via: Via = "wrapper" if wrapped else ("override" if slot == "override" else "exact")
            return {"layer": layer, "via": via, "source": _source(slot, c["attr"], pname), "attr": c["attr"]}
    return None


def _named(item: dict[str, Any], layer: Layer | None) -> Placement | None:
    """A name-only match: weaker evidence, so `via: name`; inside `layer` when the stdenv decided one."""
    # A version-less item that shares a nixpkgs name is my own script (a `fastfetch` wrapper), not
    # that package: only what it wraps can still match by name.
    groups = [(item["pname"], item.get("candidates") or {})] if item.get("version") else []
    groups += [(v["pname"], v.get("candidates") or {}) for v in item.get("via") or []]
    hits = []
    for pname, cands in groups:
        for slot, lay, c in _slots(cands):
            if c["attr"].rsplit(".", 1)[-1] == pname and layer in (None, lay):
                same = bool(c.get("version")) and c.get("version") == item.get("version")
                hits.append((lay != "stable", not same, lay, _source(slot, c["attr"], pname), c["attr"]))
    if not hits:
        return None
    # the stable slot first; within a layer, the slot whose version IS the installed one
    _, _, lay, source, attr = min(hits, key=lambda h: h[:2])
    return {"layer": lay, "via": "name", "source": source, "attr": attr}


def place(item: dict[str, Any], meta: dict[str, Any], input_drvs: list[str]) -> Placement:
    found = _exact(item.get("candidates") or {}, item["out"], item["pname"], False)
    if found:
        return found
    for v in item.get("via") or []:
        found = _exact(v.get("candidates") or {}, v["out"], v["pname"], True)
        if found:
            return found
    drvs = set(input_drvs)
    steps: list[tuple[Layer, str]] = [("unstable", "nixpkgs-unstable stdenv"), ("stable", "nixpkgs stdenv")]
    for layer, source in steps:
        if set(meta["stdenvs"][layer]) & drvs:
            return _named(item, layer) or {"layer": layer, "via": "wrapper", "source": source, "attr": None}
    return _named(item, None) or {"layer": "unresolved", "via": "none", "source": "", "attr": None}
