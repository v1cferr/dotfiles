"""The MCP server: one tool, `google_search`, over stdio."""

from __future__ import annotations

import os
from typing import Any

import httpx
from mcp.server.mcpserver import MCPServer

from google_search_mcp.search import SearchError, search

# Tried in order. The free tier's grounding quota per model is not published and changes; these
# are the Flash models third-party pricing pages listed as free in December 2026, cheapest first.
MODELS = os.environ.get(
    "GOOGLE_SEARCH_MODELS", "gemini-2.5-flash-lite,gemini-3-flash-preview,gemini-2.5-flash"
).split(",")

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
    with httpx.Client(timeout=8.0) as http:
        return search(client.models, http, query, model=MODELS, max_sources=max(1, min(max_sources, 20)))


def main() -> None:
    server.run("stdio")
