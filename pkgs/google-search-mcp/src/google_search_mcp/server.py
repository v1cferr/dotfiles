"""The MCP server: one tool, `google_search`, over stdio."""

from __future__ import annotations

import os
from typing import Any

import httpx
from mcp.server.mcpserver import MCPServer

from google_search_mcp.search import SearchError, flash_models, search

# Pinned with GOOGLE_SEARCH_MODELS (comma-separated), else discovered from the key's model list:
# Google moves models in and out of the free tier and retires names without publishing it.
PINNED = [m for m in os.environ.get("GOOGLE_SEARCH_MODELS", "").split(",") if m]
_discovered: list[str] = []

server = MCPServer(
    "google-search",
    instructions=(
        "Google Search through Gemini's grounding. Use it as a second, independent source next to "
        "web_search, and cite the returned URLs, never the answer text alone."
    ),
)


@server.tool()
def google_search(query: str, max_sources: int = 8) -> dict[str, Any]:
    """Search Google for current information. Returns Gemini's grounded answer, the queries it ran,
    numbered sources with their real URLs, and which sentences each source supports."""
    key = os.environ.get("GOOGLE_SEARCH_API_KEY")
    if not key:
        raise SearchError("GOOGLE_SEARCH_API_KEY is not set")
    from google import genai

    client = genai.Client(api_key=key)
    if not PINNED and not _discovered:
        _discovered.extend(flash_models(client.models.list()))
    candidates = PINNED or _discovered
    if not candidates:
        raise SearchError("the key lists no Flash model; set GOOGLE_SEARCH_MODELS")
    with httpx.Client(timeout=8.0) as http:
        result = search(client.models, http, query, model=candidates, max_sources=max(1, min(max_sources, 20)))
    # The model that answered goes first next time, so later calls skip the ones without quota.
    if not PINNED and result["model"] in _discovered:
        _discovered.remove(result["model"])
        _discovered.insert(0, result["model"])
    return result


def main() -> None:
    server.run("stdio")
