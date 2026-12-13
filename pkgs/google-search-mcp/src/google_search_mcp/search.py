"""One Google search through Gemini's grounding, turned into citable sources.

Gemini answers with Google Search as a tool and reports what it used in `grounding_metadata`:
the queries it ran, the pages (chunks) and which parts of the answer each page supports. The
page links are Google redirects that expire, so each one is resolved to the real URL before it
reaches a citation ledger.
"""

from __future__ import annotations

from dataclasses import dataclass
from typing import Any, Protocol

import httpx
from mcp.server.mcpserver.exceptions import ToolError

REDIRECT_HOST = "vertexaisearch.cloud.google.com"


class SearchError(ToolError):
    """A failure the agent should read: it says what happened and what to do instead. A ToolError,
    because the MCP server hides the text of any other exception from the client."""


class Models(Protocol):
    def generate_content(self, *, model: str, contents: str, config: Any) -> Any: ...


@dataclass(frozen=True)
class Source:
    n: int
    url: str
    title: str


def resolve(http: httpx.Client, uri: str) -> str:
    """The page behind a grounding redirect; any other URL, or a redirect that fails, as is."""
    if httpx.URL(uri).host != REDIRECT_HOST:
        return uri
    try:
        response = http.get(uri, follow_redirects=False)
    except httpx.HTTPError:
        return uri
    location = response.headers.get("location")
    return location if response.is_redirect and location else uri


def grounding_config() -> Any:
    from google.genai import types

    return types.GenerateContentConfig(tools=[types.Tool(google_search=types.GoogleSearch())])


def flash_models(listed: Any, limit: int = 8) -> list[str]:
    """The Flash models a key can call, Lite first, newest first: the ones a free tier keeps."""
    names = []
    for model in listed:
        name = (model.name or "").removeprefix("models/")
        actions = model.supported_actions or []
        if "flash" in name and "generateContent" in actions and not any(
            word in name for word in ("image", "tts", "audio", "live", "embedding", "thinking-exp")
        ):
            names.append(name)
    # Lite before full Flash; within each, higher version strings first.
    names.sort(key=lambda n: ("lite" not in n, [-ord(c) for c in n]))
    return names[:limit]


def quota_violations(exc: Exception) -> str:
    """Name the quotas a 429 broke and their limits, from Google's QuotaFailure details.

    The message alone says only "you exceeded your current quota"; a limit of 0 means the free
    tier has no such quota at all, which no wait will fix."""
    body = getattr(exc, "details", None)
    error = body.get("error", body) if isinstance(body, dict) else {}
    found = []
    for item in error.get("details", []) if isinstance(error, dict) else []:
        for v in item.get("violations", []) if isinstance(item, dict) else []:
            metric = str(v.get("quotaMetric", "")).rsplit("/", 1)[-1]
            found.append(f"{metric} ({v.get('quotaId', '?')}), limit {v.get('quotaValue', '?')}")
    return "; ".join(found)


def search(models: Models, http: httpx.Client, query: str, *, model: str | list[str],
           max_sources: int, config: Any = None) -> dict[str, Any]:
    """Ask Gemini with Google Search on; return its answer, the queries and numbered sources.

    `model` may be a list: Google moves models in and out of the free tier without publishing it,
    so a model that has no quota (429) or no longer exists (404) passes the query to the next.
    """
    query = query.strip()
    if not query:
        raise SearchError("the query is empty")
    candidates = [model] if isinstance(model, str) else list(model)
    config = config if config is not None else grounding_config()
    skipped: list[str] = []
    # Google's text for the first error of each code: a 429 names the quota, a 404 says why a
    # model the key lists still cannot take the call.
    reasons: dict[int, str] = {}
    response = None
    for name in candidates:
        try:
            response = models.generate_content(model=name, contents=query, config=config)
            break
        except Exception as exc:  # the SDK's errors carry an HTTP code; anything else is unexpected
            code = getattr(exc, "code", None)
            # The SDK's message is Google's error text (status and reason), never the key or query.
            detail = str(getattr(exc, "message", "") or "")[:300]
            if code in (401, 403):
                raise SearchError(f"the Gemini API key was refused; check GOOGLE_SEARCH_API_KEY ({detail})") from exc
            if code in (404, 429):
                skipped.append(f"{name}: {code}")
                reasons.setdefault(code, f"{name}: {quota_violations(exc) or detail}")
                continue
            raise SearchError(f"Gemini failed on {name} ({code or type(exc).__name__}): {detail}") from exc
    if response is None:
        raise SearchError(
            f"no free Google quota on any model ({', '.join(skipped)}); use web_search instead"
            + "".join(f". Google said ({c}) for {r}" for c, r in sorted(reasons.items()))
        )
    served_by = name

    candidate = (response.candidates or [None])[0]
    meta = getattr(candidate, "grounding_metadata", None)
    chunks = list(getattr(meta, "grounding_chunks", None) or [])

    # Old chunk index -> source number, deduplicated by the resolved URL, at most max_sources.
    sources: list[Source] = []
    by_url: dict[str, int] = {}
    number: dict[int, int] = {}
    for index, chunk in enumerate(chunks):
        web = getattr(chunk, "web", None)
        if web is None or not web.uri:
            continue
        url = resolve(http, web.uri)
        if url not in by_url:
            if len(sources) >= max_sources:
                continue
            by_url[url] = len(sources) + 1
            sources.append(Source(by_url[url], url, web.title or web.domain or url))
        number[index] = by_url[url]

    supports = []
    for support in getattr(meta, "grounding_supports", None) or []:
        cited = sorted({number[i] for i in support.grounding_chunk_indices or [] if i in number})
        text = support.segment.text if support.segment else None
        if cited and text:
            supports.append({"text": text, "sources": cited})

    return {
        "answer": response.text or "",
        "queries": list(getattr(meta, "web_search_queries", None) or []),
        "sources": [{"n": s.n, "url": s.url, "title": s.title} for s in sources],
        "supports": supports,
        "grounded": bool(sources),
        "model": served_by,
    }
