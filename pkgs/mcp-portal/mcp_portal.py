"""The MCP portal against its declaration: docs/notes/network/mcp-portal.md.

check     probe each server, the edge with no credential and, given a token, Cloudflare's side
plan      what `apply` would change on the portal; it only reads
apply     write the declared allowlist to the portal, after a typed yes
snapshot  <port> [token file]: print the catalog of a running server, the contract the repo keeps
"""
import datetime as dt
import http.client
import json
import os
import pathlib
import socket
import ssl
import sys
import urllib.request
from typing import Any, NamedTuple

from mcp_session import Json, Loopback, Refused, breaking, catalog

API = "https://api.cloudflare.com/client/v4"
SOFT_RUNS = 3  # a soft finding waits for this many runs: a boot or a resume heals by itself
STALE_HOURS = 6  # Cloudflare syncs about every 2 hours
EXPIRY_DAYS = 30


class Finding(NamedTuple):
    key: str
    text: str
    soft: bool = False


def credential(name: str) -> str:
    """One of the unit's credentials, or nothing when run by hand."""
    path = pathlib.Path(os.environ.get("CREDENTIALS_DIRECTORY", "/nonexistent")) / name
    return path.read_text().strip() if path.exists() else ""


def locked(sid: str, server: Json) -> list[Finding]:
    """A server with its own token must refuse a caller without one, whatever is in front of it."""
    try:
        Loopback(server["port"])
    except Refused:
        return []
    except (OSError, http.client.HTTPException, ValueError) as e:
        return [Finding(f"{sid}:down", f"{sid}: no MCP answer on port {server['port']} ({e})", soft=True)]
    return [Finding(f"{sid}:unlocked", f"{sid}: it answers with NO client token")]


def check_server(sid: str, server: Json) -> list[Finding]:
    token = ""
    if server.get("auth"):
        if found := locked(sid, server):
            return found
        token = credential(f"client-{sid}")
        if not token:
            print(f"{sid}: no client token here, so its tools were NOT checked")
            return []
    try:
        mcp = Loopback(server["port"], token)
        live = catalog(mcp.tools())
    except (OSError, http.client.HTTPException, ValueError, KeyError) as e:
        return [Finding(f"{sid}:down", f"{sid}: no MCP answer on port {server['port']} ({e})", soft=True)]
    out = [Finding(f"{sid}:contract", f"{sid}: {b}. Clients that keep a tool list break: fix `allow`, then refresh them")
           for b in breaking(server["contract"], live, server["allow"])]
    probe = server["probe"]
    try:
        result = mcp.call("tools/call", {"name": probe["tool"], "arguments": probe["arguments"]})
        text = json.dumps(result)
        if result.get("isError"):
            out.append(Finding(f"{sid}:probe", f"{sid}: {probe['tool']} answered an error", soft=True))
        out += [Finding(f"{sid}:isolation", f"{sid}: {probe['tool']} returned {word!r}, which it must never see")
                for word in probe["forbid"] if word in text]
    except (OSError, http.client.HTTPException, ValueError) as e:
        out.append(Finding(f"{sid}:probe", f"{sid}: {probe['tool']} failed ({e})", soft=True))
    return out


# ---- The edge, as a stranger sees it ----

def edge_status(host: str) -> int:
    """POST /mcp with no credential, at the PUBLIC address: the LAN's split DNS answers with Caddy."""
    ask = urllib.request.Request(f"https://1.1.1.1/dns-query?name={host}&type=A", headers={"Accept": "application/dns-json"})
    with urllib.request.urlopen(ask, timeout=15) as r:
        ips = [a["data"] for a in json.load(r).get("Answer", []) if a["type"] == 1]
    if not ips:
        raise OSError(f"{host} has no public address")
    conn = http.client.HTTPSConnection(host, timeout=20)
    conn.sock = ssl.create_default_context().wrap_socket(socket.create_connection((ips[0], 443), 20), server_hostname=host)
    try:
        conn.request("POST", "/mcp", json.dumps({"jsonrpc": "2.0", "id": 1, "method": "ping"}),
                     {"Content-Type": "application/json", "Accept": "application/json, text/event-stream"})
        return conn.getresponse().status
    finally:
        conn.close()


def check_edge(host: str) -> list[Finding]:
    try:
        status = edge_status(host)
    except (OSError, http.client.HTTPException, ValueError) as e:
        return [Finding(f"{host}:edge", f"{host}: the edge did not answer ({e})", soft=True)]
    if status in (301, 302, 303, 401, 403):
        return []
    if status >= 500:
        return [Finding(f"{host}:edge", f"{host}: HTTP {status} from the edge", soft=True)]
    return [Finding(f"{host}:open", f"{host}: HTTP {status} with NO credential, so Access is not in front")]


# ---- Cloudflare's side ----

def api(token: str, path: str, method: str = "GET", body: Json | None = None) -> Any:
    request = urllib.request.Request(API + path, method=method, data=json.dumps(body).encode() if body else None,
                                     headers={"Authorization": f"Bearer {token}", "Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=30) as r:
        return json.load(r)["result"]


def cloudflare(token: str, portal: str) -> Json:
    # A token this narrow gets an EMPTY /accounts (01/01/2027); the zone it can see names the account.
    account = api(token, "/zones")[0]["account"]["id"]
    base = f"/accounts/{account}/access"
    return {"base": base,
            "portal": api(token, f"{base}/ai-controls/mcp/portals/{portal}"),
            "apps": api(token, f"{base}/apps"),
            "tokens": api(token, f"{base}/service_tokens"),
            "calls": {kind: api(token, f"{base}/ai-controls/mcp/analytics/portals/{portal}/tool-calls/timeseries"
                                f"?granularity=daily&response_status={kind}")["series"] for kind in ("success", "error")}}


def enabled(mapping: Json, kind: str) -> set[str]:
    return {t["name"] for t in mapping.get(f"updated_{kind}") or [] if t.get("enabled")}


def drift(manifest: Json, portal: Json) -> list[Finding]:
    """The portal's mappings against the declaration."""
    out = []
    there = {s["server_id"]: s for s in portal["servers"]}
    for sid in there.keys() - manifest["servers"].keys():
        out.append(Finding(f"{sid}:undeclared", f"{sid} is on the portal and not declared"))
    for sid, server in manifest["servers"].items():
        if sid not in there:
            out.append(Finding(f"{sid}:unregistered", f"{sid} is declared and not on the portal"))
            continue
        mapping, allow = there[sid], set(server["allow"])
        if not mapping.get("default_disabled"):
            out.append(Finding(f"{sid}:default", f"{sid}: default_disabled is off, so every new tool is exposed"))
        for name in sorted(enabled(mapping, "tools") - allow):
            out.append(Finding(f"{sid}:exposed:{name}", f"{sid}: the portal exposes {name}, which is not declared"))
        for name in sorted(allow - enabled(mapping, "tools")):
            out.append(Finding(f"{sid}:hidden:{name}", f"{sid}: {name} is declared and the portal hides it"))
        for name in sorted(enabled(mapping, "prompts")):
            out.append(Finding(f"{sid}:prompt:{name}", f"{sid}: the portal exposes the prompt {name}"))
        for name in sorted(allow - {t["name"] for t in mapping.get("tools") or []}):
            out.append(Finding(f"{sid}:unsynced:{name}", f"{sid}: Cloudflare's last sync did not see {name}", soft=True))
    return out


def moment(text: str) -> dt.datetime:
    """`2027-01-01 17:11:48` or `2036-09-22T23:59:12Z`, both UTC."""
    return dt.datetime.fromisoformat(text.replace("Z", "")).replace(tzinfo=dt.timezone.utc)


def check_cloudflare(manifest: Json, state: Json, now: dt.datetime) -> list[Finding]:
    out = drift(manifest, state["portal"])
    for s in state["portal"]["servers"]:
        sid = s["server_id"]
        if s.get("status") != "ready":
            out.append(Finding(f"{sid}:sync", f"{sid}: the portal says {s.get('status')}: {s.get('error') or 'no detail'}", soft=True))
        synced = s.get("last_successful_sync")
        if not synced or now - moment(synced) > dt.timedelta(hours=STALE_HOURS):
            out.append(Finding(f"{sid}:stale", f"{sid}: the last good sync was {synced or 'never'}", soft=True))
    apps = {a.get("domain"): a for a in state["apps"]}
    for host in hosts(manifest):
        if host not in apps:
            out.append(Finding(f"{host}:app", f"{host} has no Access application"))
            continue
        for policy in apps[host].get("policies") or []:
            everyone = any("everyone" in rule for rule in policy.get("include") or [])
            if policy["decision"] == "bypass" or everyone:
                out.append(Finding(f"{host}:policy", f"{host}: the policy {policy['name']!r} lets anyone in"))
    for t in state["tokens"]:
        left = (moment(t["expires_at"]) - now).days
        if left < EXPIRY_DAYS:
            out.append(Finding(f"token:{t['name']}", f"the service token {t['name']} expires in {left} days"))
    # What 01/01/2027 looked like: a client with an old tool list, every call refused at the portal.
    good = {d["day"]: d["count"] for d in state["calls"]["success"]}
    bad = {d["day"]: d["count"] for d in state["calls"]["error"] if d["count"]}
    if bad and not good.get(max(bad)):
        out.append(Finding("calls", f"every tool call on {max(bad)} failed ({bad[max(bad)]}): a client may hold an old tool list"))
    return out


def hosts(manifest: Json) -> list[str]:
    return [manifest["portal"]["hostname"], *(s["hostname"] for s in manifest["servers"].values())]


# ---- Apply ----

def body(manifest: Json, portal: Json) -> Json:
    """The PUT's `servers` REPLACES the whole list, so each mapping keeps its own fields."""
    servers = []
    for s in portal["servers"]:
        servers.append({"server_id": s["server_id"], "on_behalf": bool(s.get("on_behalf")), "default_disabled": True,
                        "updated_prompts": [],
                        "updated_tools": [{"name": n, "enabled": True} for n in manifest["servers"][s["server_id"]]["allow"]]})
    kept = {k: portal[k] for k in ("name", "hostname", "description", "code_mode", "secure_web_gateway") if portal.get(k) is not None}
    return {**kept, "servers": servers}


def apply(manifest: Json, token: str, write: bool) -> int:
    state = cloudflare(token, manifest["portal"]["id"])
    found = [f for f in drift(manifest, state["portal"]) if ":unsynced:" not in f.key]
    for f in found:
        print(f"- {f.text}")
    if not found:
        print("the portal matches the declaration")
        return 0
    if not write:
        return 0
    if any(f.key.endswith((":undeclared", ":unregistered")) for f in found):
        print("apply only edits servers that are both declared and registered: see the note for a new one", file=sys.stderr)
        return 1
    if input("Write this to the portal? Type yes: ") != "yes":
        return 1
    portal = manifest["portal"]["id"]
    api(token, f"{state['base']}/ai-controls/mcp/portals/{portal}", "PUT", body(manifest, state["portal"]))
    left = drift(manifest, api(token, f"{state['base']}/ai-controls/mcp/portals/{portal}"))
    print("written. A client that keeps a tool list (ChatGPT) needs its Refresh now" if not left else f"still different: {left}")
    return 1 if left else 0


# ---- The run ----

def remember(found: list[Finding], old: Json, today: str) -> tuple[Json, list[Finding]]:
    """The next state, and what is worth an alarm now: once confirmed, then once a day."""
    state, due = {}, []
    for f in found:
        was = old.get(f.key, {"runs": 0, "told": ""})
        entry = {"runs": was["runs"] + 1, "told": was["told"]}
        if entry["runs"] >= (SOFT_RUNS if f.soft else 1) and entry["told"] != today:
            entry["told"] = today
            due.append(f)
        state[f.key] = entry
    return state, due


def status(found: list[Finding], unchecked: list[str], now: dt.datetime) -> Json:
    """For the MCP page, which needs no login: each finding's key, and its text stays in the journal."""
    return {"checked": now.isoformat(timespec="seconds"), "unchecked": unchecked, "problems": [f.key for f in found]}


def check(manifest: Json, token: str) -> int:
    found = [f for sid, s in manifest["servers"].items() for f in check_server(sid, s)]
    found += [f for host in hosts(manifest) for f in check_edge(host)]
    if token:
        try:
            found += check_cloudflare(manifest, cloudflare(token, manifest["portal"]["id"]), dt.datetime.now(dt.timezone.utc))
        except (OSError, ValueError, KeyError, IndexError) as e:
            found.append(Finding("api", f"Cloudflare's API did not answer as expected ({e!r})", soft=True))
    else:
        print("no API token: the portal's own state was NOT checked")
    for f in found:
        print(f"{'soft' if f.soft else 'HARD'}  {f.text}")
    print(f"{len(found)} finding(s) over {len(manifest['servers'])} server(s)")
    home = os.environ.get("STATE_DIRECTORY")
    if not home:  # by hand: everything counts, and nothing is remembered
        return 1 if found else 0
    path = pathlib.Path(home) / "findings.json"
    old = json.loads(path.read_text()) if path.exists() else {}
    state, due = remember(found, old, dt.date.today().isoformat())
    path.write_text(json.dumps(state))
    unchecked = [sid for sid, s in manifest["servers"].items() if s.get("auth") and not credential(f"client-{sid}")]
    (pathlib.Path(home) / "status.json").write_text(json.dumps(status(found, unchecked, dt.datetime.now().astimezone())))
    return 1 if due else 0


def main(argv: list[str]) -> int:
    if len(argv) in (2, 3) and argv[0] == "snapshot":
        key = pathlib.Path(argv[2]).read_text().strip() if len(argv) == 3 else ""
        print(json.dumps(catalog(Loopback(int(argv[1]), key).tools()), indent=2))
        return 0
    if argv not in (["check"], ["plan"], ["apply"]):
        print(__doc__, file=sys.stderr)
        return 2
    manifest = json.loads(pathlib.Path(os.environ["MCP_PORTAL_MANIFEST"]).read_text())
    token = os.environ.get("CLOUDFLARE_API_TOKEN", "") or credential("cloudflare")
    if argv == ["check"]:
        return check(manifest, token)
    if not token:
        print("plan and apply need CLOUDFLARE_API_TOKEN: see the note", file=sys.stderr)
        return 2
    return apply(manifest, token, write=argv == ["apply"])


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
