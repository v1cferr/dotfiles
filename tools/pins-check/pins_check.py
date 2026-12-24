"""Is every pinned URL still at its origin, and is no bump failing night after night?

The R2 cache keeps serving a build whose source is gone, so nothing else asks: docs/notes/repo/pins-check.md
Exit 0: fine. Exit 2: an alarm, listed in the report. Anything else: the check itself broke.
"""

import argparse
import datetime as dt
import io
import json
import os
import subprocess
import sys
import time
import urllib.error
import urllib.request
import zipfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from typing import Any, Callable, NamedTuple

USER_AGENT = "nix-pins-check/1"  # generic on purpose: a host learns nothing about whose check this is
NIGHTS = 3  # failed nights in a row that make an alarm
WINDOW = dt.timedelta(days=7)  # an older report says nothing about now
TIMEOUT = 20.0
RETRY_WAIT = 60.0
GH_WAITS = (30, 60, 120)
WORKERS = 6

Api = Callable[[str], bytes]


class Probe(NamedTuple):
    state: str  # ok | gone | unclear
    detail: str


class Night(NamedTuple):
    made: dt.datetime
    doc: dict[str, Any]


def pins(repo: Path) -> dict[str, str]:
    """name -> url of everything the bumps write: pkgs/*/source.json, and each entry of a sources.json."""
    found: dict[str, str] = {}
    for f in sorted(repo.glob("pkgs/*/source.json")):
        found[f.parent.name] = json.loads(f.read_text())["url"]
    for f in sorted(repo.glob("pkgs/*/sources.json")):
        for entry, body in json.loads(f.read_text()).items():
            found[f"{f.parent.name}/{entry}"] = body["url"]
    return found


def probe(url: str, timeout: float = TIMEOUT) -> Probe:
    """The GET a fetch would send, closed before the body.

    No HEAD, which some hosts refuse, and no Range: forgecdn answers 404 to one (24/12/2026).
    """
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    try:
        with urllib.request.urlopen(req, timeout=timeout) as r:
            # No pin is a web page, so HTML is a "not found" page that answers 200.
            if r.headers.get_content_type() == "text/html":
                return Probe("unclear", "answered a web page")
            return Probe("ok", str(r.status))
    except urllib.error.HTTPError as e:
        e.close()
        return Probe("gone" if e.code in (404, 410) else "unclear", f"HTTP {e.code}")
    except Exception as e:  # DNS, TLS, a timeout, garbage: all of them "could not tell"
        return Probe("unclear", f"{type(e).__name__}: {getattr(e, 'reason', e)}")


def probe_all(urls: dict[str, str], wait: float, ask: Callable[[str], Probe] = probe) -> dict[str, Probe]:
    """Every pin once, then the ones that did not answer once more: `gone` takes both tries."""

    def ask_each(names: list[str]) -> dict[str, Probe]:
        with ThreadPoolExecutor(WORKERS) as pool:
            return dict(zip(names, pool.map(lambda n: ask(urls[n]), names)))

    first = ask_each(list(urls))
    bad = [n for n, p in first.items() if p.state != "ok"]
    if not bad:
        return first
    time.sleep(wait)
    for name, again in ask_each(bad).items():
        if again.state == "gone" and first[name].state != "gone":
            again = Probe("unclear", f"{first[name].detail}, then {again.detail}")
        elif again.state == "unclear" and first[name].state == "gone":
            again = Probe("unclear", f"{first[name].detail}, then {again.detail}")
        first[name] = again
    return first


def gh_api(path: str) -> bytes:
    """`gh api`, with patience: a blip of GitHub's API is not an alarm, a refusal that lasts is."""
    for wait in (*GH_WAITS, None):
        got = subprocess.run(["gh", "api", path], capture_output=True)
        if got.returncode == 0:
            return got.stdout
        if wait is None:
            break
        time.sleep(wait)
    raise RuntimeError(f"gh api {path}: {got.stderr.decode(errors='replace').strip()[:300]}")


def nights(slug: str, artifact: str, api: Api, now: dt.datetime) -> list[Night]:
    """The artifact of the newest nights, newest first, one per UTC day: five runs in a day are one night."""
    listed = json.loads(api(f"repos/{slug}/actions/artifacts?name={artifact}&per_page=50"))["artifacts"]
    found: list[Night] = []
    for a in sorted(listed, key=lambda a: str(a["created_at"]), reverse=True):
        made = dt.datetime.fromisoformat(a["created_at"])
        run = a["workflow_run"]
        # Only main's own runs: a fork's pull request could upload an artifact with this name.
        ours = run["head_branch"] == "main" and run["head_repository_id"] == run["repository_id"]
        if a["expired"] or not ours or now - made > WINDOW or any(n.made.date() == made.date() for n in found):
            continue
        with zipfile.ZipFile(io.BytesIO(api(f"repos/{slug}/actions/artifacts/{a['id']}/zip"))) as z:
            found.append(Night(made, json.loads(z.read(z.namelist()[0]))))
        if len(found) == NIGHTS:
            break
    return found


def failed_bumps(doc: dict[str, Any]) -> dict[str, dict[str, Any]]:
    return {r["name"]: r for r in doc["rows"] if r["reason"].startswith("bump failed")}


def stuck_bumps(reports: list[Night], slug: str, api: Api) -> list[str]:
    """Bumps that failed on every one of the last NIGHTS reports, on the same installed version."""
    if len(reports) < NIGHTS:
        return []
    failed = [failed_bumps(n.doc) for n in reports]
    out = []
    for name, row in sorted(failed[0].items()):
        if any(name not in f or f[name]["installed"] != row["installed"] for f in failed[1:]):
            continue
        since = reports[0].made.strftime("%Y-%m-%dT%H:%M:%SZ")
        path = row["source"] if row["source"].startswith("pkgs/") else f"pkgs/{name}"
        if json.loads(api(f"repos/{slug}/commits?path={path}&since={since}&per_page=1")):
            continue  # touched after the last report: the next nightly judges the fix
        out.append(f"{name}: its bump failed {NIGHTS} nights in a row ({row['error'] or 'behind upstream'})")
    return out


def stuck_urls(probes: dict[str, Probe], urls: dict[str, str], before: list[Night], today: dt.date) -> list[str]:
    """URLs that gave no clear answer tonight nor on the NIGHTS - 1 nights before, whatever the reason."""
    past = [n for n in before if n.made.date() != today][: NIGHTS - 1]
    if len(past) < NIGHTS - 1:
        return []
    return [
        f"{name}: no clear answer {NIGHTS} nights in a row ({p.detail})"
        for name, p in sorted(probes.items())
        if p.state == "unclear" and all(n.doc["unclear"].get(name) == urls[name] for n in past)
    ]


def main(argv: list[str] | None = None, api: Api = gh_api, now: dt.datetime | None = None) -> int:
    ap = argparse.ArgumentParser(prog="pins-check", description=__doc__)
    ap.add_argument("--repo", default=".")
    ap.add_argument("--slug", help="owner/name on GitHub; without it only the URLs are checked")
    ap.add_argument("--out", help="where to write tonight's pins.json, which the next nights read")
    ap.add_argument("--retry-wait", type=float, default=RETRY_WAIT, help="seconds before the second try")
    args = ap.parse_args(argv)
    now = now or dt.datetime.now(dt.timezone.utc)

    urls = pins(Path(args.repo))
    probes = probe_all(urls, args.retry_wait)
    unclear = {n: urls[n] for n, p in probes.items() if p.state == "unclear"}
    if args.out:  # before anything that can fail, so a night is never lost
        Path(args.out).write_text(json.dumps({"unclear": unclear}, indent=1) + "\n")

    alarms = [f"{n}: the pinned URL is gone ({p.detail} twice)" for n, p in sorted(probes.items()) if p.state == "gone"]
    if args.slug:
        reports = nights(args.slug, "outdated", api, now)
        if not reports:
            alarms.append(f"the nightly left no outdated report in {WINDOW.days} days")
        alarms += stuck_bumps(reports, args.slug, api)
        alarms += stuck_urls(probes, urls, nights(args.slug, "pins", api, now), now.date())

    lines = [f"{len(urls)} pinned URLs, {len(alarms)} alarm(s), {len(unclear)} with no clear answer tonight"]
    lines += [f"- ALARM {a}" for a in alarms]
    lines += [f"- unclear {n}: {probes[n].detail}" for n in sorted(unclear)]
    print("\n".join(lines))
    if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(summary, "a") as f:
            f.write("\n".join(lines) + "\n")
    if alarms and (output := os.environ.get("GITHUB_OUTPUT")):
        with open(output, "a") as f:
            f.write("alarms<<PINS_EOF\n" + "\n".join(alarms) + "\nPINS_EOF\n")
    return 2 if alarms else 0


if __name__ == "__main__":
    sys.exit(main())
