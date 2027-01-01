"""What the page says, on a small catalog with one server of each kind."""
import copy
import html.parser
import pathlib
import tempfile
import unittest

import mcp_page as p

SERVER = {"what": "x", "signIn": "None", "address": "127.0.0.1:1", "public": None, "tools": {}, "hidden": 0}
CATALOG = {
    "portal": "mcp.example.dev",
    "clients": [{"id": "chatgpt", "label": "ChatGPT", "file": "host.nix", "remote": True, "uses": {"notes": "notes", "shop": "shop"}},
                {"id": "codex", "label": "Codex", "file": "codex.toml", "uses": {"notes": "work", "docs": "docs"}}],
    "servers": {
        "notes": {**SERVER, "name": "Notes", "zone": "out", "public": "memory.example.dev", "hidden": 2,
                  "tools": {"read": {"what": "Read", "writes": False, "needs": ["id"]}, "edit": {"what": "Edit", "writes": True, "needs": []}}},
        "shop": {**SERVER, "name": "Shop", "zone": "out", "public": "shop.example.dev",
                 "tools": {"find": {"what": "Find", "writes": False, "needs": []}}},
        "work": {**SERVER, "name": "Work <b>", "zone": "in"},
        "docs": {**SERVER, "name": "Docs", "zone": "away"},
        "spare": {**SERVER, "name": "Spare", "zone": "in"}}}
GOOD = {"checked": "2027-01-01T17:33:05-03:00", "unchecked": [], "problems": []}


class Links(html.parser.HTMLParser):
    def __init__(self):
        super().__init__()
        self.found, self.open = [], []

    def handle_starttag(self, tag, attrs):
        self.found += [v for k, v in attrs if k == "href"]
        if tag not in ("meta", "link", "br"):
            self.open.append(tag)

    def handle_endtag(self, tag):
        assert self.open.pop() == tag, tag


class Page(unittest.TestCase):
    def test_every_link_lands_and_every_tag_closes(self):
        pages = p.site(CATALOG, GOOD)
        for name, text in pages.items():
            links = Links()
            links.feed(text)
            self.assertEqual(links.open, [], name)
            for href in links.found:
                if href.startswith(("https:", "data:")) or "/assets/" in f"/{href}":
                    continue
                target = (pathlib.PurePath("/root", name).parent / href / "index.html")
                self.assertIn(str(pathlib.Path(target).resolve().relative_to("/root")), pages, f"{name}: {href}")

    def test_names_are_escaped(self):
        self.assertNotIn("Work <b>", "".join(p.site(CATALOG, GOOD).values()))

    def test_what_the_declarations_say(self):
        titles = [n[1] for n in p.notices(CATALOG, GOOD)]
        self.assertEqual(titles, ["Notes can be changed from outside", "“notes” is the name of 2 servers", "Nobody uses Spare"])

    def test_a_write_alone_on_the_portal_is_no_notice(self):
        alone = copy.deepcopy(CATALOG)
        del alone["servers"]["shop"], alone["clients"][0]["uses"]["shop"]
        self.assertNotIn("Notes can be changed from outside", [n[1] for n in p.notices(alone, GOOD)])

    def test_problems_reach_their_server(self):
        bad = {**GOOD, "problems": ["notes:down", "shop.example.dev:open", "token:x", "notes:exposed:rm", "shop:brand-new", "gone:undeclared"]}
        self.assertEqual(p.problems(CATALOG, bad), {
            "notes": [p.KINDS["down"], p.KINDS["exposed"]], "shop": [p.KINDS["open"], p.OTHER], "": [p.KINDS["token"], p.KINDS["undeclared"]]})
        self.assertEqual(p.health(CATALOG, bad, "notes")[0], "bad")

    def test_silence_is_never_good_news(self):
        self.assertEqual(p.health(CATALOG, {}, "notes")[0], "")
        self.assertEqual(p.health(CATALOG, {**GOOD, "unchecked": ["notes"]}, "notes")[0], "")
        self.assertEqual(p.health(CATALOG, GOOD, "work"), ("", "Not checked"))
        self.assertEqual(p.health(CATALOG, GOOD, "notes"), ("good", "No problems at 17:33 on 01/01/2027"))

    def test_a_server_that_left_leaves_the_folder(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = pathlib.Path(tmp)
            p.write(out, {"index.html": "a", "servers/old/index.html": "b"}, out)
            p.write(out, {"index.html": "c"}, out)
            self.assertEqual([f.name for f in out.rglob("*.html")], ["index.html"])
            self.assertEqual((out / "index.html").read_text(), "c")


if __name__ == "__main__":
    unittest.main()
