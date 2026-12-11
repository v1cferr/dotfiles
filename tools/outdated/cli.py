"""The entry point of outdated: `report` (the nightly) gathers and writes outdated.json; `show` (home) reads it."""

import argparse
import hashlib
import json
import os
import re
import sys
from pathlib import Path
from typing import Any, Callable

import home
import inputs as inputs_mod
import layers
import report
import sources
from layers import Placement
from reasons import Row
from report import Facts
from sources import GitHub, Run

INVENTORY = "import {repo}/tools/outdated/inventory.nix {{ flake = builtins.getFlake \"{repo}\"; host = \"{host}\"; }}"
UNSTABLE = "pkgs.unstable."
LLM = "pkgs.unstable.llm-agents."


def parse_held(text: str) -> set[str]:
    """`Held back (fetch failed): a b` (the nightly's file), or bare names, one or more per line."""
    held: set[str] = set()
    for line in text.splitlines():
        held |= set(re.split(r"[\s,]+", line.split(":", 1)[-1].strip())) - {""}
    return held


def input_drvs(drvs: list[str], run: Run) -> dict[str, list[str]]:
    """drvPath -> the store paths of its direct inputDrvs, from one `nix derivation show` for all."""
    found: dict[str, list[str]] = {}
    if not drvs:
        return found
    shown = json.loads(run(["nix", "derivation", "show", *drvs]))
    for key, body in (shown.get("derivations") or shown).items():
        ins = (body.get("inputs") or {}).get("drvs") or body.get("inputDrvs") or {}
        found["/nix/store/" + os.path.basename(key)] = ["/nix/store/" + os.path.basename(k) for k in ins]
    return found


def place_all(items: list[dict[str, Any]], meta: dict[str, Any], run: Run) -> tuple[list[Placement], dict[str, str]]:
    """Exact matches need no derivation; the rest (name, stdenv evidence) get their inputDrvs, batched.

    When `nix derivation show` fails those rows stay unplaced (`unresolved`) with the error, and the
    report goes on.
    """
    first = [layers.place(it, meta, []) for it in items]
    weak = [p["via"] in ("name", "none") for p in first]
    todo = [it["drvPath"] for it, w in zip(items, weak) if w]
    try:
        drvs = input_drvs(todo, run)
    except (RuntimeError, ValueError) as e:
        msg = f"nix derivation show failed: {e}"
        unresolved: Placement = {"layer": "unresolved", "via": "none", "source": "", "attr": None}
        return (
            [dict(unresolved) if w else p for p, w in zip(first, weak)],  # type: ignore[misc]
            {it["name"]: msg for it, w in zip(items, weak) if w},
        )
    return (
        [layers.place(it, meta, drvs.get(it["drvPath"], [])) if w else p for it, p, w in zip(items, first, weak)],
        {},
    )


def _hint(item: dict[str, Any], place: Placement) -> dict[str, Any]:
    hint: dict[str, Any] = dict(item.get("srcHint") or {"kind": "none"})
    if hint["kind"] == "none":
        for v in item.get("via") or []:
            if (v.get("srcHint") or {}).get("kind") not in (None, "none"):
                hint = dict(v["srcHint"])
                break
    if place["via"] != "override":
        hint.pop("rev", None)  # a src rev is the tag the package builds, not a pin: ask for the newest release
    # Repology, the weaker source, only for an exact match, and never for a package of my own.
    if hint["kind"] not in ("github", "gitlab") and place["via"] in ("exact", "override") and not place["source"].startswith(("pkgs/", "inputs.")):
        hint["name"] = item["pname"]  # Repology, the weaker source, only when the match is exact
    return hint


def no_source(hint: dict[str, Any]) -> str:
    """Why an own package has no upstream version: no source at all, or one that is not a forge."""
    return "own package, no upstream" if hint["kind"] == "none" else "url source, not read"


def gather(items: list[dict[str, Any]], places: list[Placement], repo: Path, run: Run) -> tuple[dict[str, Facts], list[Row]]:
    """The facts per item, and a row for every vendored check result no item consumed (wow-addons, horizon-shaders, antigravity-ide)."""
    facts: dict[str, Facts] = {it["name"]: {} for it in items}
    live = [(it, p) for it, p in zip(items, places) if p["layer"] in ("upstream", "unstable")]

    def fail(names: list[str], what: str, e: Exception) -> None:
        for n in names:
            facts[n]["error"] = f"{what}: {e}"

    # unstable layer: the same attribute at the head of nixos-unstable and of master, or llm-agents main
    chan = [(it, p["attr"][len(UNSTABLE):]) for it, p in live if p["attr"] and p["attr"].startswith(UNSTABLE) and not p["attr"].startswith(LLM)]
    llm = [(it, p["attr"][len(LLM):]) for it, p in live if p["attr"] and p["attr"].startswith(LLM)]
    for ref, key in (("nixos-unstable", "head"), ("master", "master")):
        try:
            got = sources.channel_versions([a for _, a in chan], ref, run=run) if chan else {}
        except RuntimeError as e:
            fail([it["name"] for it, _ in chan], f"{ref} eval failed", e)
            continue
        for it, a in chan:
            facts[it["name"]][key] = got.get(a)  # type: ignore[literal-required]
    try:
        got = sources.llm_agents_versions([a for _, a in llm], run=run) if llm else {}
        for it, a in llm:
            facts[it["name"]]["head"] = got.get(a)
    except RuntimeError as e:
        fail([it["name"] for it, _ in llm], "llm-agents eval failed", e)

    # vendored: the bump's own `latest`, so the report asks what the bump asks
    vend = sources.vendored(repo)
    gh = GitHub()
    gh.prefetch([(h["owner"], h["repo"]) for it, p in live for h in [_hint(it, p)] if h["kind"] == "github" and not h.get("rev")])
    consumed: set[str] = set()
    for it, p in live:
        f = facts[it["name"]]
        name = (p["attr"] or "").rsplit(".", 1)[-1]
        if p["source"].startswith("pkgs/") and name in vend:
            consumed.add(name)
            cur, latest, err, behind = vend[name]
            f.update({"vendored": True, "installed": cur or None, "upstream": latest, "error": err, "behind": behind, "upstream_source": "vendored"})  # type: ignore[typeddict-item]
            continue
        hint = _hint(it, p)
        if p["source"].startswith(("pkgs/", "inputs.")) and hint["kind"] not in ("github", "gitlab"):
            if p["source"].startswith("pkgs/"):
                f["error"] = f.get("error") or no_source(hint)
            continue  # an input's own row says what is known of it
        try:
            n = sources.upstream(hint, gh=gh)
        except Exception as e:  # a source answering garbage costs its row, never the report
            n = {"version": None, "source": "none", "error": f"unexpected answer: {e!r}", "behind": None}
        f["upstream"], f["upstream_source"] = n["version"], n["source"]
        f["behind"] = n["behind"]
        f["error"] = f.get("error") or n["error"]
    extra = [report.vendored_row(name, *vend[name]) for name in sorted(set(vend) - consumed)]
    return facts, extra


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def report_cmd(args: argparse.Namespace, run: Run = sources.default_run) -> int:
    repo = Path(args.repo).resolve()
    inv = json.loads(run(["nix", "eval", "--impure", "--json", "--expr", INVENTORY.format(repo=repo, host=args.host)]))
    meta, items = inv[0]["meta"], inv[1:]
    held_file = Path(args.held)
    held = parse_held(held_file.read_text()) if held_file.exists() else set()  # the nightly writes it only when it held something back
    places, placing = place_all(items, meta, run)
    rows_input = inputs_mod.inspect(meta["inputs"], held)
    facts, extra = gather(items, places, repo, run)
    for name, msg in placing.items():
        facts[name]['error'] = msg
    commit = run(["git", "-C", str(repo), "rev-parse", "HEAD"]).strip()
    doc = report.build(inv, places, facts, rows_input, gate_ok=args.gate_ok == "true", lock_sha256=sha256(Path(args.lock) if args.lock else repo / "flake.lock"), commit=commit, extra=extra)
    Path(args.out).write_text(json.dumps(doc, indent=1) + "\n")
    print(report.render(doc, only_alarms=False, local_lock_sha256=None))
    summary = os.environ.get("GITHUB_STEP_SUMMARY")
    if summary:
        with open(summary, "a") as f:
            f.write(report.markdown(doc) + "\n")
    return 0


def nix_closure(roots: list[str]) -> set[str]:
    return set(sources.default_run(["nix", "path-info", "-r", *roots]).split())


def home_cmd(args: argparse.Namespace, run: Run, closure: Callable[[list[str]], set[str]]) -> int:
    """`outdated` / `outdated show`: the table and the deps line; `--brief`: alarms only, never an error."""
    repo = args.top_repo or os.environ.get("NH_FLAKE")  # programs.nh.flake, the repo's single source of truth
    if not repo:
        if args.brief:
            return 0
        print("outdated: no repo: pass --repo or set NH_FLAKE", file=sys.stderr)
        return 1
    try:
        doc = home.fetch_latest(run, repo)
        if doc is None:
            if args.brief:
                return 0
            print("outdated: could not fetch the latest report (gh offline, logged out or no artifact)", file=sys.stderr)
            return 1
        lock = Path(repo) / "flake.lock"
        text = report.render(doc, only_alarms=args.brief, local_lock_sha256=sha256(lock) if lock.exists() else None, show_stable=args.all)
        if not args.brief:
            try:
                text += "\n" + home.deps_summary(doc, closure)
            except Exception:
                pass  # no nix, or the current system is not realised: the table stands alone
    except Exception as e:  # a malformed report must not break `upgrade`
        if args.brief:
            return 0
        print(f"outdated: could not read the report: {e}", file=sys.stderr)
        return 1
    if text:
        print(text)
    return 0


def main(argv: list[str] | None = None, run: Run = sources.default_run, closure: Callable[[list[str]], set[str]] = nix_closure) -> int:
    ap = argparse.ArgumentParser(prog="outdated", description="With no subcommand: show.")
    ap.add_argument("--brief", action="store_true", help="only the alarms (what `upgrade` prints); silent when offline")
    ap.add_argument("--repo", dest="top_repo", help="the checkout whose flake.lock the report is compared with (default: $NH_FLAKE)")
    ap.add_argument("--all", action="store_true", help="also the stable (26.11) rows, which never ask for anything")
    sub = ap.add_subparsers(dest="cmd")
    show = sub.add_parser("show", help="the latest nightly report as a table, plus the deps line (the default)")
    show.add_argument("--repo", dest="top_repo", default=argparse.SUPPRESS, help="as above")
    show.add_argument("--all", action="store_true", default=argparse.SUPPRESS, help="as above")
    r = sub.add_parser("report", help="gather every source and write outdated.json")
    r.add_argument("--host", required=True)
    r.add_argument("--held", required=True, help="the run's held-back file (a missing one means none held)")
    r.add_argument("--gate-ok", required=True, choices=["true", "false"])
    r.add_argument("--out", required=True)
    r.add_argument("--repo", default=".")
    r.add_argument("--lock", help="the flake.lock to hash (default: REPO/flake.lock); CI points it at the committed one")
    args = ap.parse_args(argv)
    if args.cmd == "report":
        return report_cmd(args, run)
    return home_cmd(args, run, closure)


if __name__ == "__main__":
    sys.exit(main())
