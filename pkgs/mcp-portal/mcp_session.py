"""One MCP session over Streamable HTTP on loopback, and the catalog a client depends on."""
import http.client
import json
from typing import Any

Json = dict[str, Any]


class Refused(OSError):
    """The server wants a token, or another one."""


class Loopback:
    """One MCP session with a server on 127.0.0.1."""

    def __init__(self, port: int, token: str = "") -> None:
        self.port, self.token, self.session, self.n = port, token, "", 0
        self.call("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                                 "clientInfo": {"name": "mcp-portal", "version": "1"}})
        self.send({"jsonrpc": "2.0", "method": "notifications/initialized"})

    def send(self, message: Json) -> str:
        headers = {"Content-Type": "application/json", "Accept": "application/json, text/event-stream",
                   "MCP-Protocol-Version": "2025-06-18"}
        if self.token:
            headers["Authorization"] = f"Bearer {self.token}"
        if self.session:
            headers["Mcp-Session-Id"] = self.session
        conn = http.client.HTTPConnection("127.0.0.1", self.port, timeout=20)
        try:
            conn.request("POST", "/mcp", json.dumps(message), headers)
            answer = conn.getresponse()
            self.session = answer.getheader("Mcp-Session-Id") or self.session
            body = answer.read().decode()
        finally:
            conn.close()
        if answer.status == 401:
            raise Refused("HTTP 401: the server refused the token" if self.token else "HTTP 401 with no token")
        if answer.status >= 300:
            raise OSError(f"HTTP {answer.status}: {body[:120]}")
        return body

    def call(self, method: str, params: Json) -> Json:
        self.n += 1
        return parse(self.send({"jsonrpc": "2.0", "id": self.n, "method": method, "params": params}))

    def tools(self) -> list[Json]:
        found: list[Json] = []
        params: Json = {}
        while True:
            page = self.call("tools/list", params)
            found += page["tools"]
            if not page.get("nextCursor"):
                return found
            params = {"cursor": page["nextCursor"]}


def parse(body: str) -> Json:
    """The result of a JSON-RPC answer, sent as JSON or as one server-sent event."""
    for line in body.splitlines():
        line = line.removeprefix("data: ")
        if line.startswith("{"):
            message = json.loads(line)
            if "error" in message:
                raise OSError(f"JSON-RPC error: {message['error'].get('message')}")
            if "result" in message:
                result: Json = message["result"]
                return result
    raise OSError("no JSON-RPC result in the answer")


# ---- The contract ----

def fields(schema: Json, prefix: str = "") -> dict[str, bool]:
    """Each parameter and whether it is required, the ones inside objects and lists (`needs[].name`) too."""
    found = {}
    for name, inner in schema.get("properties", {}).items():
        found[prefix + name] = name in schema.get("required", [])
        path = prefix + name
        while isinstance(inner.get("items"), dict):
            inner, path = inner["items"], path + "[]"
        found.update(fields(inner, path + "."))
    return found


def catalog(tools: list[Json]) -> Json:
    """Each tool with its parameters: what a client that kept the old list depends on."""
    out: Json = {}
    for tool in sorted(tools, key=lambda t: str(t["name"])):
        known = fields(tool.get("inputSchema") or {})
        out[tool["name"]] = {"required": sorted(n for n in known if known[n]), "optional": sorted(n for n in known if not known[n])}
    return out


def breaking(contract: Json, live: Json, allow: list[str]) -> list[str]:
    """What would fail for a client that still holds the contract, allowed tools only."""
    out = []
    for name in allow:
        if name not in live:
            out.append(f"{name} is gone from the server")
            continue
        old, new = contract[name], live[name]
        gone = set(old["required"] + old["optional"]) - set(new["required"] + new["optional"])
        if gone:
            out.append(f"{name} lost {', '.join(sorted(gone))}")
        needs = set(new["required"]) - set(old["required"])
        if needs:
            out.append(f"{name} now requires {', '.join(sorted(needs))}")
    return out
