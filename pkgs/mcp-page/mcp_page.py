"""The page of my MCP servers, as plain HTML: docs/notes/network/mcp-page.md.

mcp-page <catalog.json> <assets> <out>   write the site; the last check comes as the credential `status`
"""
import datetime as dt
import html
import json
import os
import pathlib
import sys
from typing import Any

Json = dict[str, Any]

ZONES = (("out", "Reachable from the internet", "Through {portal}, after my GitHub sign-in. Everyone else gets a refusal."),
         ("in", "Only on this machine", "No address outside. Programs here start them or call a local port."),
         ("away", "Run by someone else", "My clients call out to them, so what I send leaves the house."))

# What each finding of `mcp-portal check` means, by its kind. A new kind still shows, as the last line.
KINDS = {"down": "It does not answer", "unlocked": "It answers a caller that has no token",
         "contract": "Its tools are not the ones the clients were given", "probe": "The test call failed",
         "isolation": "It returned something it must never show", "undeclared": "It is on the portal and not declared",
         "unregistered": "It is declared and not on the portal", "default": "The portal would show its new tools by itself",
         "exposed": "The portal shows a tool that is not declared", "hidden": "The portal hides a declared tool",
         "prompt": "The portal shows one of its prompts", "unsynced": "Cloudflare has not seen one of its tools",
         "sync": "Cloudflare cannot sync it", "stale": "Cloudflare has not synced it for hours",
         "edge": "Its public address does not answer", "open": "Its public address lets a stranger in",
         "app": "Its public address has no Access application", "policy": "An Access policy lets anyone in",
         "token": "A service token is about to expire", "calls": "Every call failed on the last day with calls",
         "api": "Cloudflare's API did not answer"}
OTHER = "Something needs attention"
REPO = "https://github.com/v1cferr/dotfiles/blob/main/"


def e(text: object) -> str:
    return html.escape(str(text))


def joined(words: list[str]) -> str:
    return words[0] if len(words) == 1 else f"{', '.join(words[:-1])} and {words[-1]}"


def counted(n: int, word: str) -> str:
    return f"{n} {word}{'' if n == 1 else 's'}"


def users(catalog: Json, sid: str) -> list[Json]:
    return [c for c in catalog["clients"] if sid in c["uses"].values()]


def problems(catalog: Json, status: Json) -> dict[str, list[str]]:
    """Plain sentences by server id, with the portal's own under an empty id."""
    public = {s["public"]: sid for sid, s in catalog["servers"].items() if s.get("public")}
    out: dict[str, list[str]] = {}
    for key in status.get("problems", []):
        who, _, kind = key.partition(":")
        sid = public.get(who, who)
        alone = who in ("token", "calls", "api")
        text = KINDS.get(who if alone else kind.partition(":")[0], OTHER)
        known = out.setdefault(sid if sid in catalog["servers"] else "", [])
        if text not in known:
            known.append(text)
    return out


def when(status: Json) -> str:
    moment = dt.datetime.fromisoformat(status["checked"])
    return f"{moment:%H:%M} on {moment:%d/%m/%Y}"


def health(catalog: Json, status: Json, sid: str) -> tuple[str, str]:
    """One server's state: the CSS class and the words."""
    if catalog["servers"][sid]["zone"] != "out":
        return "", "Not checked"
    if not status:
        return "", "Waiting for the first check since the start"
    if bad := problems(catalog, status).get(sid):
        return "bad", f"{'. '.join(bad)}. Seen at {when(status)}"
    if sid in status.get("unchecked", []):
        return "", f"Only its address was checked, at {when(status)}"
    return "good", f"No problems at {when(status)}"


def notices(catalog: Json, status: Json) -> list[tuple[str, str, str]]:
    """What deserves a look: the last check's findings first, then what the declarations say."""
    servers, out = catalog["servers"], []
    for sid, texts in problems(catalog, status).items():
        name = servers[sid]["name"] if sid else "The portal"
        out.append(("bad", f"{name} needs attention", f"{'. '.join(texts)}. The log: journalctl -u mcp-portal-check -n 20"))
    exposed = [s for s in servers.values() if s["zone"] == "out"]
    for s in exposed:
        writes = [n for n, t in s["tools"].items() if t["writes"]]
        others = [o["name"] for o in exposed if o is not s]
        if writes and others:
            out.append(("warn", f"{s['name']} can be changed from outside",
                        f"{joined(writes)} {'is' if len(writes) == 1 else 'are'} open to a conversation that also reads {joined(others)}."))
    names: dict[str, dict[str, list[str]]] = {}
    for c in catalog["clients"]:
        for key, sid in c["uses"].items():
            names.setdefault(key, {}).setdefault(sid, []).append(c["label"])
    for key, by in names.items():
        if len(by) > 1:
            out.append(("", f"“{key}” is the name of {len(by)} servers",
                        f"{joined([f'{servers[sid]['name']} in {joined(who)}' for sid, who in by.items()])}."))
    for sid, s in servers.items():
        if not users(catalog, sid):
            out.append(("", f"Nobody uses {s['name']}", "It is described and no client has it. Turn it on or take it out."))
    return out


# ---- HTML ----

def shell(title: str, body: str, up: str) -> str:
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'self'; font-src 'self'; img-src data:">
<meta name="referrer" content="no-referrer">
<title>{e(title)}</title>
<link rel="icon" href="data:,">
<link rel="stylesheet" href="{up}assets/theme.css">
<link rel="stylesheet" href="{up}assets/style.css">
</head>
<body>
{body}
</body>
</html>
"""


def grid(catalog: Json, rows: list[str], picked: str, up: str) -> str:
    """Servers by clients, one table for each zone."""
    clients, out = catalog["clients"], []
    for zone, title, note in ZONES:
        mine = [sid for sid in rows if catalog["servers"][sid]["zone"] == zone]
        if not mine:
            continue
        head = "".join(f'<th scope="col"><a href="{up if c["id"] == picked else f"{up}clients/{c["id"]}/"}"'
                       f'{" aria-current=\"page\"" if c["id"] == picked else ""}>{e(c["label"])}</a></th>' for c in clients)
        lines = []
        for sid in mine:
            s = catalog["servers"][sid]
            cells = "".join(f'<td><span class="dot {"on" if sid in c["uses"].values() else ""} {"far" if c.get("remote") else ""}">'
                            f'<span class="sr">{"Uses it" if sid in c["uses"].values() else "No"}</span></span></td>' for c in clients)
            lines.append(f'<tr><th scope="row"><a href="{up}servers/{sid}/"><b>{e(s["name"])}</b><span>{e(s["what"])}</span></a></th>{cells}</tr>')
        out.append(f'<section><h2>{title}</h2><p class="soft">{e(note.format(portal=catalog["portal"]))}</p><div class="scroll"><table class="grid">'
                   f'<thead><tr><th scope="col"><span class="sr">Server</span></th>{head}</tr></thead>'
                   f'<tbody>{"".join(lines)}</tbody></table></div></section>')
    return "".join(out)


def home(catalog: Json, status: Json) -> str:
    look = "".join(f'<li class="{kind}"><b>{e(title)}</b><span>{e(text)}</span></li>' for kind, title, text in notices(catalog, status))
    look = f'<section class="look"><h2>Worth a look</h2><ul>{look}</ul></section>' if look else ""
    checked = f"The portal was checked at {when(status)}." if status else "The portal waits for its first check since the start."
    return shell("MCP servers", f"""<main class="wide">
<header><h1>MCP servers</h1>
<p>{counted(len(catalog["servers"]), "server")}, {counted(len(catalog["clients"]), "client")}. {checked}</p></header>
{look}
<p class="key"><span class="dot on"></span>The client uses the server<span class="dot on far"></span>It does, from outside this machine</p>
{grid(catalog, list(catalog["servers"]), "", "./")}
<p class="soft">Not here: the servers in a project's own .mcp.json, and the connectors of a claude.ai account. Neither is declared in this repository.</p>
</main>""", "./")


def client_page(catalog: Json, client: Json) -> str:
    rows = [sid for sid in catalog["servers"] if sid in client["uses"].values()]
    return shell(f"{client['label']}, MCP servers", f"""<main class="wide">
<header><p><a href="../../">All servers</a></p><h1>{e(client["label"])}</h1>
<p>{counted(len(rows), "server")}, declared in <a class="mono" href="{REPO}{e(client["file"])}">{e(client["file"])}</a></p></header>
{grid(catalog, rows, client["id"], "../../")}
</main>""", "../../")


def route(catalog: Json, sid: str) -> list[tuple[str, str]]:
    """The hops between a client and the server."""
    s, who = catalog["servers"][sid], users(catalog, sid)
    if not who:
        return [("Turned off", "No client has it")]
    here = [c["label"] for c in who if not c.get("remote")]
    if s["zone"] == "out":
        far = joined([c["label"] for c in who if c.get("remote")])
        return [(far, "Signed in with GitHub"), (catalog["portal"], f"Shows {len(s['tools'])} of {len(s['tools']) + s['hidden']} tools"),
                (s["public"], "Only the portal gets in"), (s["address"], "This machine")]
    return [(joined(here), "On this machine"), (s["address"], "Someone else runs it" if s["zone"] == "away" else "This machine")]


def tools(s: Json) -> str:
    if not s["tools"]:
        return '<p class="soft">Not recorded here. The server sends its list when a client connects.</p>'
    note = (f"The {len(s['tools'])} that ChatGPT gets. The other {s['hidden']} stay on this machine." if s["hidden"]
            else f"All {len(s['tools'])} are open to ChatGPT.")
    rows = "".join(f'<tr><th scope="row" class="mono">{e(name)}</th><td>{e(t["what"])}</td><td class="soft">{e(", ".join(t["needs"]) or "nothing")}</td>'
                   f'<td class="{"warn" if t["writes"] else "soft"}">{"Writes" if t["writes"] else "Reads"}</td></tr>' for name, t in s["tools"].items())
    return (f'<p class="soft">{note}</p><div class="scroll"><table class="tools"><thead><tr><th scope="col">Name</th><th scope="col">What it does</th>'
            f'<th scope="col">Needs</th><th scope="col">Effect</th></tr></thead><tbody>{rows}</tbody></table></div>')


def server_page(catalog: Json, status: Json, sid: str) -> str:
    s, who = catalog["servers"][sid], users(catalog, sid)
    menu = ""
    for zone, title, _ in ZONES:
        links = "".join(f'<a href="../{i}/"{" aria-current=\"page\"" if i == sid else ""}>{e(o["name"])}</a>'
                        for i, o in catalog["servers"].items() if o["zone"] == zone)
        menu += f"<p>{title}</p>{links}" if links else ""
    hops = "".join(f"<li><b>{e(a)}</b><span>{e(b)}</span></li>" for a, b in route(catalog, sid))
    near = [c["label"] for c in who if not c.get("remote")] if s["zone"] == "out" else []
    direct = f'<p class="soft">On this machine, straight to it and with every tool: {e(joined(near))}.</p>' if near else ""
    css, state = health(catalog, status, sid)
    used = ", ".join(f'<a href="../../clients/{c["id"]}/">{e(c["label"])}</a>' for c in who) or "Nobody"
    files = "<br>".join(f'<a class="mono" href="{REPO}{e(f)}">{e(f)}</a>' for f in dict.fromkeys(c.get("files", {}).get(sid, c["file"]) for c in who)) or "No client"
    return shell(f"{s['name']}, MCP servers", f"""<div class="split">
<nav aria-label="Servers"><a class="top" href="../../">MCP servers</a>{menu}</nav>
<main><p class="back"><a href="../../">All servers</a></p>
<header><h1>{e(s["name"])}</h1><p>{e(s["what"])}</p></header>
<section><h2>How a request gets here</h2><ol class="route">{hops}</ol>{direct}</section>
<section><h2>Tools</h2>{tools(s)}</section>
<section><h2>Details</h2><dl>
<div><dt>Used by</dt><dd>{used}</dd></div>
<div><dt>Sign-in</dt><dd>{e(s["signIn"])}</dd></div>
<div><dt>Last check</dt><dd class="{css}">{e(state)}</dd></div>
<div><dt>Address</dt><dd class="mono">{e(s["address"])}</dd></div>
<div><dt>Declared in</dt><dd>{files}</dd></div>
</dl></section></main></div>""", "../../")


def site(catalog: Json, status: Json) -> dict[str, str]:
    pages = {"index.html": home(catalog, status)}
    pages |= {f"clients/{c['id']}/index.html": client_page(catalog, c) for c in catalog["clients"]}
    return pages | {f"servers/{sid}/index.html": server_page(catalog, status, sid) for sid in catalog["servers"]}


def write(out: pathlib.Path, pages: dict[str, str], assets: pathlib.Path) -> None:
    """Each file is swapped whole, so a reader never gets half a page; what left the catalog leaves here."""
    for name, text in pages.items():
        path = out / name
        path.parent.mkdir(parents=True, exist_ok=True)
        new = path.with_suffix(".new")
        new.write_text(text)
        new.replace(path)
    for old in out.rglob("*.html"):
        if str(old.relative_to(out)) not in pages:
            old.unlink()
    link = out / "assets.new"
    link.unlink(missing_ok=True)
    link.symlink_to(assets)
    link.replace(out / "assets")


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    held = pathlib.Path(os.environ.get("CREDENTIALS_DIRECTORY", "/nonexistent")) / "status"
    status = json.loads(held.read_text()) if held.exists() else {}
    pages = site(json.loads(pathlib.Path(argv[0]).read_text()), status)
    write(pathlib.Path(argv[2]), pages, pathlib.Path(argv[1]))
    print(f"{len(pages)} pages in {argv[2]}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
