import asyncio
from types import SimpleNamespace as NS

import httpx
import pytest

from google_search_mcp.search import SearchError, flash_models, resolve, search

REDIRECT = "https://vertexaisearch.cloud.google.com/grounding-api-redirect/"


def redirects(table):
    """An HTTP client whose Google redirects point where `table` says; other hosts are errors."""

    def handler(request):
        target = table.get(str(request.url))
        if target is None:
            return httpx.Response(404)
        return httpx.Response(302, headers={"location": target})

    return httpx.Client(transport=httpx.MockTransport(handler))


def chunk(uri, title=None, domain=None):
    return NS(web=NS(uri=uri, title=title, domain=domain))


def support(text, *indices):
    return NS(segment=NS(text=text), grounding_chunk_indices=list(indices))


class Models:
    def __init__(self, response=None, error=None):
        self.response, self.error, self.calls = response, error, []

    def generate_content(self, *, model, contents, config):
        self.calls.append((model, contents))
        if self.error:
            raise self.error
        return self.response


def response(text, chunks=(), supports=(), queries=()):
    meta = NS(grounding_chunks=list(chunks), grounding_supports=list(supports),
              web_search_queries=list(queries))
    return NS(text=text, candidates=[NS(grounding_metadata=meta)])


def test_resolve_follows_only_google_redirects():
    http = redirects({REDIRECT + "a": "https://example.org/a"})
    assert resolve(http, REDIRECT + "a") == "https://example.org/a"
    assert resolve(http, "https://example.org/b") == "https://example.org/b"
    # A redirect that does not redirect stays as it came, rather than becoming nothing.
    assert resolve(http, REDIRECT + "gone") == REDIRECT + "gone"


def test_search_numbers_deduplicates_and_maps_supports():
    http = redirects({
        REDIRECT + "1": "https://a.example/x",
        REDIRECT + "2": "https://b.example/y",
        REDIRECT + "3": "https://a.example/x",  # the same page twice
    })
    models = Models(response(
        "Answer.",
        chunks=[chunk(REDIRECT + "1", "A"), chunk(REDIRECT + "2", None, "b.example"),
                chunk(REDIRECT + "3", "A again")],
        supports=[support("First claim.", 0, 2), support("Second claim.", 1), support("Lost.", 9)],
        queries=["q one"],
    ))
    out = search(models, http, "  what  ", model="m", max_sources=8, config=object())
    assert models.calls == [("m", "what")]
    assert out["sources"] == [
        {"n": 1, "url": "https://a.example/x", "title": "A"},
        {"n": 2, "url": "https://b.example/y", "title": "b.example"},
    ]
    assert out["supports"] == [
        {"text": "First claim.", "sources": [1]},
        {"text": "Second claim.", "sources": [2]},
    ]
    assert out["queries"] == ["q one"] and out["grounded"] is True


def test_search_caps_sources():
    http = redirects({REDIRECT + str(i): f"https://s{i}.example" for i in range(5)})
    models = Models(response("x", chunks=[chunk(REDIRECT + str(i), str(i)) for i in range(5)],
                             supports=[support("claim", 0, 4)]))
    out = search(models, http, "q", model="m", max_sources=2, config=object())
    assert [s["n"] for s in out["sources"]] == [1, 2]
    assert out["supports"] == [{"text": "claim", "sources": [1]}]


def test_search_without_grounding():
    out = search(Models(NS(text="plain", candidates=[NS(grounding_metadata=None)])), redirects({}),
                 "q", model="m", max_sources=8, config=object())
    assert out == {"answer": "plain", "queries": [], "sources": [], "supports": [], "grounded": False,
                   "model": "m"}


def test_search_falls_over_models_without_quota():
    class Picky(Models):
        def generate_content(self, *, model, contents, config):
            self.calls.append((model, contents))
            if model != "third":
                error = Exception("no")
                error.code = 429 if model == "first" else 404
                raise error
            return response("ok")

    models = Picky()
    out = search(models, redirects({}), "q", model=["first", "second", "third"], max_sources=8,
                 config=object())
    assert [m for m, _ in models.calls] == ["first", "second", "third"]
    assert out["model"] == "third"


@pytest.mark.parametrize(("code", "words"), [(429, "quota"), (403, "key"), (500, "500")])
def test_search_errors_say_what_to_do(code, words):
    error = Exception("boom")
    error.code = code
    with pytest.raises(SearchError, match=words):
        search(Models(error=error), redirects({}), "q", model="m", max_sources=8, config=object())


def test_empty_query_is_refused():
    with pytest.raises(SearchError, match="empty"):
        search(Models(), redirects({}), "   ", model="m", max_sources=8, config=object())


def test_server_lists_one_tool(monkeypatch):
    from google_search_mcp import server

    tools = asyncio.run(server.server.list_tools())
    assert [t.name for t in tools] == ["google_search"]
    monkeypatch.delenv("GOOGLE_SEARCH_API_KEY", raising=False)
    with pytest.raises(SearchError, match="GOOGLE_SEARCH_API_KEY"):
        server.google_search("q")


def test_flash_models_keeps_callable_flash_lite_first():
    def m(name, actions=("generateContent",)):
        return NS(name="models/" + name, supported_actions=list(actions))

    listed = [m("gemini-3.6-flash"), m("gemini-3.5-flash-lite"), m("gemini-4-pro"),
              m("gemini-3.8-flash"), m("gemini-3.6-flash-image"), m("text-embedding-004"),
              m("gemini-3.1-flash-lite"), m("gemini-3.8-flash-live", ("bidiGenerateContent",))]
    assert flash_models(listed) == [
        "gemini-3.5-flash-lite", "gemini-3.1-flash-lite", "gemini-3.8-flash", "gemini-3.6-flash",
    ]


def test_quota_error_carries_googles_reason():
    error = Exception("boom")
    error.code = 429
    error.message = "Quota exceeded for metric: grounding, limit: 0"
    with pytest.raises(SearchError, match=r"Google said \(429\) for m: Quota exceeded .* limit: 0"):
        search(Models(error=error), redirects({}), "q", model="m", max_sources=8, config=object())


def test_quota_error_names_the_broken_quota():
    error = Exception("boom")
    error.code = 429
    error.message = "You exceeded your current quota"
    error.details = {"error": {"details": [{"@type": "type.googleapis.com/google.rpc.QuotaFailure",
        "violations": [{"quotaMetric": "generativelanguage.googleapis.com/search_grounding_requests",
                        "quotaId": "SearchGroundingPerDay-FreeTier", "quotaValue": "0"}]}]}}
    with pytest.raises(SearchError, match=r"search_grounding_requests \(SearchGroundingPerDay-FreeTier\), limit 0"):
        search(Models(error=error), redirects({}), "q", model="m", max_sources=8, config=object())
