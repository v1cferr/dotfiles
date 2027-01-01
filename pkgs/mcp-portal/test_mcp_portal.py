"""The judgement, on the shapes Cloudflare's API returned on 01/01/2027."""
import copy
import datetime as dt
import unittest
import unittest.mock

import mcp_portal as m
import mcp_session

NOW = dt.datetime(2027, 1, 1, 18, tzinfo=dt.timezone.utc)
CONTRACT = {"bm_search": {"required": [], "optional": ["project", "query"]},
            "bm_read": {"required": ["identifier"], "optional": ["project"]},
            "bm_delete": {"required": ["identifier"], "optional": []}}
MANIFEST = {"portal": {"id": "mcp", "hostname": "mcp.example.dev"},
            "servers": {"general": {"hostname": "memory.example.dev", "port": 1, "allow": ["bm_search", "bm_read"],
                                    "contract": CONTRACT, "probe": {"tool": "bm_search", "arguments": {}, "forbid": []}}}}
ME = {"name": "only me", "decision": "allow", "include": [{"email": {"email": "x"}}]}
STATE = {"portal": {"name": "mcp", "hostname": "mcp.example.dev", "code_mode": "off", "secure_web_gateway": False,
                    "servers": [{"server_id": "general", "on_behalf": False, "default_disabled": True, "status": "ready",
                                 "last_successful_sync": "2027-01-01 17:11:48", "updated_prompts": [],
                                 "tools": [{"name": n} for n in CONTRACT],
                                 "updated_tools": [{"name": n, "enabled": True} for n in ("bm_search", "bm_read")]}]},
         "apps": [{"domain": "mcp.example.dev", "policies": [ME]}, {"domain": "memory.example.dev", "policies": [ME]}],
         "tokens": [{"name": "mcp-portal", "expires_at": "2036-09-22T23:59:12Z"}],
         "calls": {"success": [], "error": []}}


def keys(change=None):
    state = copy.deepcopy(STATE)
    if change:
        change(state, state["portal"]["servers"][0])
    return {f.key for f in m.check_cloudflare(MANIFEST, state, NOW)}


class Cloudflare(unittest.TestCase):
    def test_healthy(self):
        self.assertEqual(keys(), set())

    def test_exposed_tool(self):
        self.assertEqual(keys(lambda s, g: g["updated_tools"].append({"name": "bm_delete", "enabled": True})), {"general:exposed:bm_delete"})

    def test_a_disabled_entry_is_not_exposed(self):
        self.assertEqual(keys(lambda s, g: g["updated_tools"].append({"name": "bm_delete", "enabled": False})), set())

    def test_open_by_default(self):
        self.assertEqual(keys(lambda s, g: g.update(default_disabled=False)), {"general:default"})

    def test_the_rename_of_december(self):
        def rename(s, g):
            g["updated_tools"] = [{"name": "search_notes", "enabled": True}]
        self.assertEqual(keys(rename), {"general:exposed:search_notes", "general:hidden:bm_search", "general:hidden:bm_read"})

    def test_the_421_of_october(self):
        found = keys(lambda s, g: g.update(status="error", last_successful_sync="2026-10-28 20:00:00"))
        self.assertEqual(found, {"general:sync", "general:stale"})

    def test_undeclared_server(self):
        self.assertIn("x:undeclared", keys(lambda s, g: s["portal"]["servers"].append({**g, "server_id": "x"})))

    def test_expiring_token(self):
        self.assertEqual(keys(lambda s, g: s["tokens"][0].update(expires_at="2027-01-20T00:00:00Z")), {"token:mcp-portal"})

    def test_missing_app_and_open_policies(self):
        self.assertEqual(keys(lambda s, g: s["apps"].pop()), {"memory.example.dev:app"})
        for policy in ({"name": "b", "decision": "bypass"}, {"name": "e", "decision": "allow", "include": [{"everyone": {}}]}):
            self.assertEqual(keys(lambda s, g: s["apps"][1].update(policies=[policy])), {"memory.example.dev:policy"})

    def test_a_client_with_an_old_list(self):
        def calls(good):
            return lambda s, g: s["calls"].update(error=[{"day": "2027-01-01", "count": 2}], success=[{"day": "2027-01-01", "count": good}])
        self.assertEqual(keys(calls(0)), {"calls"})
        self.assertEqual(keys(calls(5)), set())

    def test_the_put_keeps_the_portal(self):
        state = copy.deepcopy(STATE)
        state["portal"]["servers"][0]["updated_tools"] = []
        put = m.body(MANIFEST, state["portal"])
        self.assertEqual((put["code_mode"], put["secure_web_gateway"]), ("off", False))
        self.assertEqual(m.drift(MANIFEST, {"servers": [{**STATE["portal"]["servers"][0], **put["servers"][0]}]}), [])


class Contract(unittest.TestCase):
    def test_breaking(self):
        live = copy.deepcopy(CONTRACT)
        self.assertEqual(m.breaking(CONTRACT, live, ["bm_search", "bm_read"]), [])
        del live["bm_delete"]  # hidden, so nobody outside depends on it
        live["bm_read"] = {"required": ["identifier", "project"], "optional": []}
        live["bm_search"] = {"required": [], "optional": ["project", "text"]}
        self.assertEqual(m.breaking(CONTRACT, live, ["bm_search", "bm_read"]), ["bm_search lost query", "bm_read now requires project"])

    def test_inside_a_list(self):
        def tool(field):
            needs = {"type": "array", "items": {"properties": {field: {}, "not": {"items": {"type": "string"}}}, "required": [field]}}
            return mcp_session.catalog([{"name": "plan", "inputSchema": {"properties": {"needs": needs}, "required": ["needs"]}}])
        self.assertEqual(tool("name"), {"plan": {"required": ["needs", "needs[].name"], "optional": ["needs[].not"]}})
        self.assertEqual(m.breaking(tool("name"), tool("title"), ["plan"]),
                         ["plan lost needs[].name", "plan now requires needs[].title"])

    def test_answers(self):
        self.assertEqual(mcp_session.parse('event: message\ndata: {"id":1,"result":{"a":1}}\n\n'), {"a": 1})
        self.assertEqual(mcp_session.parse('{"id":1,"result":{"a":1}}'), {"a": 1})
        with self.assertRaises(OSError):
            mcp_session.parse('{"id":1,"error":{"message":"no"}}')


class ClientToken(unittest.TestCase):
    SERVER = {"port": 1, "auth": True, "contract": CONTRACT, "allow": ["bm_search"],
              "probe": {"tool": "bm_search", "arguments": {}, "forbid": []}}

    def found(self, accepts, held):
        """The findings for a server that accepts these tokens, when the check holds this one."""
        class Server:
            def __init__(self, _port, token=""):
                if token not in accepts:
                    raise mcp_session.Refused("HTTP 401")

            def tools(self):
                return [{"name": "bm_search", "inputSchema": {"properties": {"project": {}, "query": {}}}}]

            def call(self, _method, _params):
                return {}
        with unittest.mock.patch.object(m, "Loopback", Server), unittest.mock.patch.object(m, "credential", lambda _name: held):
            return {f.key for f in m.check_server("shop", self.SERVER)}

    def test_it_refuses_a_stranger_and_knows_the_check(self):
        self.assertEqual(self.found(["good"], "good"), set())

    def test_it_lets_a_stranger_in(self):
        self.assertEqual(self.found(["", "good"], "good"), {"shop:unlocked"})

    def test_the_check_lost_its_access(self):
        self.assertEqual(self.found(["other"], "good"), {"shop:down"})


class Status(unittest.TestCase):
    def test_it_carries_no_text(self):
        found = [m.Finding("general:down", "general: no answer on port 8765 (refused)", soft=True)]
        self.assertEqual(m.status(found, ["shop"], NOW),
                         {"checked": "2027-01-01T18:00:00+00:00", "unchecked": ["shop"], "problems": ["general:down"]})


class Alarm(unittest.TestCase):
    def test_soft_waits_and_both_repeat_daily(self):
        found, state, due = [m.Finding("s", "", soft=True), m.Finding("h", "")], {}, []
        for _ in range(3):
            state, now = m.remember(found, state, "2027-01-01")
            due.append([f.key for f in now])
        self.assertEqual(due, [["h"], [], ["s"]])
        self.assertEqual([f.key for f in m.remember(found, state, "2027-01-02")[1]], ["s", "h"])
        self.assertEqual(m.remember([], state, "2027-01-02")[0], {})


class Account(unittest.TestCase):
    def test_it_comes_from_the_zone(self):
        """A narrow token sees an empty /accounts."""
        def api(_token, path):
            return {"/accounts": [], "/zones": [{"account": {"id": "abc"}}]}.get(path, {"series": []})
        with unittest.mock.patch.object(m, "api", api):
            self.assertEqual(m.cloudflare("t", "mcp")["base"], "/accounts/abc/access")


if __name__ == "__main__":
    unittest.main()
