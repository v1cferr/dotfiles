"""The page of my MCP servers, as plain HTML: docs/notes/network/mcp-page.md.

mcp-page <catalog.json> <assets> <out>   write the site; the last check comes as the credential `status`
mcp-page check <catalog.json>            fail on a sentence that has no Portuguese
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


class Tongue:
    """One language of the site. English is the source; another one is a table from it."""

    def __init__(self, code: str = "en", folder: str = "", table: dict[str, str] | None = None) -> None:
        self.code, self.folder, self.table = code, folder, table
        self.missing: set[str] = set()

    def __call__(self, text: str, **fill: object) -> str:
        if self.table is not None:
            if text not in self.table:
                self.missing.add(text)
            text = self.table.get(text, text)
        return text.format(**fill) if fill else text

    def joined(self, words: list[str]) -> str:
        return words[0] if len(words) == 1 else self("{most} and {last}", most=", ".join(words[:-1]), last=words[-1])

    def counted(self, n: int, one: str, many: str) -> str:
        return f"{n} {self(one if n == 1 else many)}"


def tongues() -> list[Tongue]:
    table = json.loads(pathlib.Path(__file__).with_name("pt-br.json").read_text())
    return [Tongue(), Tongue("pt-BR", "pt/", table)]


def e(text: object) -> str:
    return html.escape(str(text))


def users(catalog: Json, sid: str) -> list[Json]:
    return [c for c in catalog["clients"] if sid in c["uses"].values()]


def problems(t: Tongue, catalog: Json, status: Json) -> dict[str, list[str]]:
    """Plain sentences by server id, with the portal's own under an empty id."""
    public = {s["public"]: sid for sid, s in catalog["servers"].items() if s.get("public")}
    out: dict[str, list[str]] = {}
    for key in status.get("problems", []):
        who, _, kind = key.partition(":")
        sid = public.get(who, who)
        alone = who in ("token", "calls", "api")
        text = t(KINDS.get(who if alone else kind.partition(":")[0], OTHER))
        known = out.setdefault(sid if sid in catalog["servers"] else "", [])
        if text not in known:
            known.append(text)
    return out


def when(t: Tongue, status: Json) -> str:
    moment = dt.datetime.fromisoformat(status["checked"])
    return t("{time} on {day}", time=f"{moment:%H:%M}", day=f"{moment:%d/%m/%Y}")


def health(t: Tongue, catalog: Json, status: Json, sid: str) -> tuple[str, str]:
    """One server's state: the CSS class and the words."""
    if catalog["servers"][sid]["zone"] != "out":
        return "", t("Not checked")
    if not status:
        return "", t("Waiting for the first check since the start")
    if bad := problems(t, catalog, status).get(sid):
        return "bad", t("{found}. Seen at {when}", found=". ".join(bad), when=when(t, status))
    if sid in status.get("unchecked", []):
        return "", t("Only its address was checked, at {when}", when=when(t, status))
    return "good", t("No problems at {when}", when=when(t, status))


def notices(t: Tongue, catalog: Json, status: Json) -> list[tuple[str, str, str]]:
    """What deserves a look: the last check's findings first, then what the declarations say."""
    servers, out = catalog["servers"], []
    for sid, texts in problems(t, catalog, status).items():
        name = servers[sid]["name"] if sid else t("The portal")
        out.append(("bad", t("{name} needs attention", name=name),
                    t("{found}. The log: journalctl -u mcp-portal-check -n 20", found=". ".join(texts))))
    exposed = [s for s in servers.values() if s["zone"] == "out"]
    for s in exposed:
        writes = [n for n, tool in s["tools"].items() if tool["writes"]]
        others = [o["name"] for o in exposed if o is not s]
        if writes and others:
            out.append(("warn", t("{name} can be changed from outside", name=s["name"]),
                        t("A conversation that reads {others} can also use {tools}.", others=t.joined(others), tools=t.joined(writes))))
    names: dict[str, dict[str, list[str]]] = {}
    for c in catalog["clients"]:
        for key, sid in c["uses"].items():
            names.setdefault(key, {}).setdefault(sid, []).append(c["label"])
    for key, by in names.items():
        if len(by) > 1:
            out.append(("", t("“{key}” is the name of {n} servers", key=key, n=len(by)),
                        t.joined([t("{server} in {clients}", server=servers[sid]["name"], clients=t.joined(who)) for sid, who in by.items()]) + "."))
    for sid, s in servers.items():
        if not users(catalog, sid):
            out.append(("", t("Nobody uses {name}", name=s["name"]), t("It is described and no client has it. Turn it on or take it out.")))
    return out


# ---- HTML ----

def other(t: Tongue, here: str, up: str) -> str:
    """The same page in the other language."""
    code, folder, name = ("pt-BR", "pt/", "Português") if t.code == "en" else ("en", "", "English")
    return f'<a class="tongue" lang="{code}" hreflang="{code}" href="{up}{"../" if t.folder else ""}{folder}{here}">{name}</a>'


def shell(t: Tongue, title: str, body: str, up: str) -> str:
    root = f"{up}{'../' if t.folder else ''}"
    return f"""<!doctype html>
<html lang="{t.code}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'self'; font-src 'self'; img-src data:">
<meta name="referrer" content="no-referrer">
<title>{e(title)}</title>
<link rel="icon" href="data:,">
<link rel="stylesheet" href="{root}assets/theme.css">
<link rel="stylesheet" href="{root}assets/style.css">
</head>
<body>
{body}
</body>
</html>
"""


def grid(t: Tongue, catalog: Json, rows: list[str], picked: str, up: str) -> str:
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
                            f'<span class="sr">{t("Uses it") if sid in c["uses"].values() else t("No")}</span></span></td>' for c in clients)
            lines.append(f'<tr><th scope="row"><a href="{up}servers/{sid}/"><b>{e(s["name"])}</b><span>{e(t(s["what"]))}</span></a></th>{cells}</tr>')
        out.append(f'<section><h2>{e(t(title))}</h2><p class="soft">{e(t(note, portal=catalog["portal"]))}</p><div class="scroll"><table class="grid">'
                   f'<thead><tr><th scope="col"><span class="sr">{e(t("Server"))}</span></th>{head}</tr></thead>'
                   f'<tbody>{"".join(lines)}</tbody></table></div></section>')
    return "".join(out)


def home(t: Tongue, catalog: Json, status: Json) -> str:
    look = "".join(f'<li class="{kind}"><b>{e(title)}</b><span>{e(text)}</span></li>' for kind, title, text in notices(t, catalog, status))
    look = f'<section class="look"><h2>{e(t("Worth a look"))}</h2><ul>{look}</ul></section>' if look else ""
    checked = t("The portal was checked at {when}.", when=when(t, status)) if status else t("The portal waits for its first check since the start.")
    size = f"{t.counted(len(catalog['servers']), 'server', 'servers')}, {t.counted(len(catalog['clients']), 'client', 'clients')}"
    return shell(t, t("MCP servers"), f"""<main class="wide">
<header><div class="bar"><h1>{e(t("MCP servers"))}</h1>{other(t, "", "./")}</div>
<p>{e(size)}. {e(checked)}</p></header>
{look}
<p class="key"><span class="dot on"></span>{e(t("The client uses the server"))}<span class="dot on far"></span>{e(t("It does, from outside this machine"))}</p>
{grid(t, catalog, list(catalog["servers"]), "", "./")}
<p class="soft">{e(t("Not here: the servers in a project's own .mcp.json, and the connectors of a claude.ai account. Neither is declared in this repository."))}</p>
</main>""", "./")


def client_page(t: Tongue, catalog: Json, client: Json) -> str:
    rows = [sid for sid in catalog["servers"] if sid in client["uses"].values()]
    return shell(t, f"{client['label']}, {t('MCP servers')}", f"""<main class="wide">
<header><div class="bar"><a href="../../">{e(t("All servers"))}</a>{other(t, f"clients/{client['id']}/", "../../")}</div><h1>{e(client["label"])}</h1>
<p>{e(t.counted(len(rows), "server", "servers"))}. {e(t("Declared in"))} <a class="mono" href="{REPO}{e(client["file"])}">{e(client["file"])}</a></p></header>
{grid(t, catalog, rows, client["id"], "../../")}
</main>""", "../../")


def route(t: Tongue, catalog: Json, sid: str) -> list[tuple[str, str]]:
    """The hops between a client and the server."""
    s, who = catalog["servers"][sid], users(catalog, sid)
    if not who:
        return [(t("Turned off"), t("No client has it"))]
    here = [c["label"] for c in who if not c.get("remote")]
    if s["zone"] == "out":
        far = t.joined([c["label"] for c in who if c.get("remote")])
        return [(far, t("Signed in with GitHub")), (catalog["portal"], t("Shows {n} of {total} tools", n=len(s["tools"]), total=len(s["tools"]) + s["hidden"])),
                (s["public"], t("Only the portal gets in")), (s["address"], t("This machine"))]
    return [(t.joined(here), t("On this machine")), (s["address"], t("Someone else runs it") if s["zone"] == "away" else t("This machine"))]


def tools(t: Tongue, s: Json) -> str:
    if not s["tools"]:
        return f'<p class="soft">{e(t("Not recorded here. The server sends its list when a client connects."))}</p>'
    n = len(s["tools"])
    note = (t("The {n} that ChatGPT gets. The other {hidden} stay on this machine.", n=n, hidden=s["hidden"]) if s["hidden"]
            else t("All {n} are open to ChatGPT.", n=n))
    rows = "".join(f'<tr><th scope="row" class="mono">{e(name)}</th><td>{e(t(tool["what"]))}</td>'
                   f'<td class="soft">{e(", ".join(tool["needs"]) or t("nothing"))}</td>'
                   f'<td class="{"warn" if tool["writes"] else "soft"}">{e(t("Writes") if tool["writes"] else t("Reads"))}</td></tr>'
                   for name, tool in s["tools"].items())
    head = "".join(f'<th scope="col">{e(t(h))}</th>' for h in ("Name", "What it does", "Needs", "Effect"))
    return (f'<p class="soft">{e(note)}</p><div class="scroll"><table class="tools"><thead><tr>{head}</tr></thead>'
            f'<tbody>{rows}</tbody></table></div>')


def server_page(t: Tongue, catalog: Json, status: Json, sid: str) -> str:
    s, who = catalog["servers"][sid], users(catalog, sid)
    menu = ""
    for zone, title, _ in ZONES:
        links = "".join(f'<a href="../{i}/"{" aria-current=\"page\"" if i == sid else ""}>{e(o["name"])}</a>'
                        for i, o in catalog["servers"].items() if o["zone"] == zone)
        menu += f"<p>{e(t(title))}</p>{links}" if links else ""
    hops = "".join(f"<li><b>{e(a)}</b><span>{e(b)}</span></li>" for a, b in route(t, catalog, sid))
    near = [c["label"] for c in who if not c.get("remote")] if s["zone"] == "out" else []
    direct = f'<p class="soft">{e(t("On this machine, straight to it and with every tool: {clients}.", clients=t.joined(near)))}</p>' if near else ""
    css, state = health(t, catalog, status, sid)
    used = ", ".join(f'<a href="../../clients/{c["id"]}/">{e(c["label"])}</a>' for c in who) or e(t("Nobody"))
    files = "<br>".join(f'<a class="mono" href="{REPO}{e(f)}">{e(f)}</a>'
                        for f in dict.fromkeys(c.get("files", {}).get(sid, c["file"]) for c in who)) or e(t("No client has it"))
    facts = (("Used by", "", used), ("Sign-in", "", e(t(s["signIn"]))), ("Last check", css, e(state)),
             ("Address", "mono", e(s["address"])), ("Declared in", "", files))
    details = "".join(f'<div><dt>{e(t(name))}</dt><dd class="{kind}">{value}</dd></div>' for name, kind, value in facts)
    return shell(t, f"{s['name']}, {t('MCP servers')}", f"""<div class="split">
<nav aria-label="{e(t("Servers"))}"><a class="top" href="../../">{e(t("MCP servers"))}</a>{menu}</nav>
<main><div class="bar"><a class="back" href="../../">{e(t("All servers"))}</a>{other(t, f"servers/{sid}/", "../../")}</div>
<header><h1>{e(s["name"])}</h1><p>{e(t(s["what"]))}</p></header>
<section><h2>{e(t("How a request gets here"))}</h2><ol class="route">{hops}</ol>{direct}</section>
<section><h2>{e(t("Tools"))}</h2>{tools(t, s)}</section>
<section><h2>{e(t("Details"))}</h2><dl>{details}</dl></section></main></div>""", "../../")


def site(catalog: Json, status: Json, languages: list[Tongue]) -> dict[str, str]:
    pages = {}
    for t in languages:
        pages[f"{t.folder}index.html"] = home(t, catalog, status)
        pages |= {f"{t.folder}clients/{c['id']}/index.html": client_page(t, catalog, c) for c in catalog["clients"]}
        pages |= {f"{t.folder}servers/{sid}/index.html": server_page(t, catalog, status, sid) for sid in catalog["servers"]}
    return pages


def untranslated(catalog: Json) -> list[str]:
    """The sentences with no Portuguese, over every page in every state the check can leave."""
    languages = tongues()
    now = "2027-01-01T00:00:00-03:00"
    first = next(iter(catalog["servers"]))
    every = [f"{kind}:x" if kind in ("token", "calls", "api") else f"{first}:{kind}" for kind in [*KINDS, "other"]]
    for status in ({}, {"checked": now, "problems": every}, {"checked": now, "unchecked": list(catalog["servers"])}):
        site(catalog, status, languages)
    return sorted(set().union(*(t.missing for t in languages)))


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
    if len(argv) == 2 and argv[0] == "check":
        for text in (left := untranslated(json.loads(pathlib.Path(argv[1]).read_text()))):
            print(f"no Portuguese in pkgs/mcp-page/pt-br.json for: {text}", file=sys.stderr)
        return 1 if left else 0
    if len(argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    held = pathlib.Path(os.environ.get("CREDENTIALS_DIRECTORY", "/nonexistent")) / "status"
    status = json.loads(held.read_text()) if held.exists() else {}
    pages = site(json.loads(pathlib.Path(argv[0]).read_text()), status, tongues())
    write(pathlib.Path(argv[2]), pages, pathlib.Path(argv[1]))
    print(f"{len(pages)} pages in {argv[2]}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
