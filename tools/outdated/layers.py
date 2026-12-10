"""Which layer a declared package comes from, proven by store-path equality in the spec's order."""

from typing import Any, Literal, TypedDict

Layer = Literal["upstream", "unstable", "stable", "unresolved"]
Via = Literal["exact", "wrapper", "override", "none"]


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
    for slot, layer in SLOTS:
        c = cands.get(slot)
        if not c:
            continue
        # The input that is llm-agents' own package is the llmAgents slot, not a package of mine.
        if slot == "input" and c["attr"].startswith(LLM_AGENTS):
            continue
        found.append((slot, layer, c))
    return found


def _from(cands: dict[str, Any], out: str, pname: str, wrapped: bool) -> Placement | None:
    slots = _slots(cands)
    for slot, layer, c in slots:
        if c["out"] == out:
            via: Via = "wrapper" if wrapped else ("override" if slot == "override" else "exact")
            return {"layer": layer, "via": via, "source": _source(slot, c["attr"], pname), "attr": c["attr"]}
    for slot, layer, c in slots:
        if c["attr"].rsplit(".", 1)[-1] == pname:
            return {"layer": layer, "via": "override", "source": _source(slot, c["attr"], pname), "attr": c["attr"]}
    return None


def place(item: dict[str, Any], meta: dict[str, Any], input_drvs: list[str]) -> Placement:
    pname = item["pname"]
    found = _from(item.get("candidates") or {}, item["out"], pname, False)
    if found:
        return found
    for v in item.get("via") or []:
        found = _from(v.get("candidates") or {}, v["out"], v["pname"], True)
        if found:
            return found
    for layer, name in (("unstable", "nixpkgs-unstable"), ("stable", "nixpkgs")):
        if set(meta["stdenvs"][layer]) & set(input_drvs):
            return {"layer": layer, "via": "wrapper", "source": f"{name} stdenv", "attr": None}  # type: ignore[typeddict-item]
    return {"layer": "unresolved", "via": "none", "source": "", "attr": None}
