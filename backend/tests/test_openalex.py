import asyncio

from app.sources.base import SourceQuery
from app.sources.providers.openalex import OpenAlexAdapter


def test_reconstruct_abstract_restores_word_order():
    index = {"people": [2], "like": [0], "cars": [1]}
    assert OpenAlexAdapter.reconstruct_abstract(index) == "like cars people"


def test_reconstruct_abstract_handles_empty_or_invalid_index():
    assert OpenAlexAdapter.reconstruct_abstract(None) is None
    assert OpenAlexAdapter.reconstruct_abstract({}) is None
    assert OpenAlexAdapter.reconstruct_abstract({"x": ["bad"]}) is None


def test_parse_works_preserves_abstract_authors_and_open_access_metadata():
    payload = {
        "results": [{
            "id": "https://openalex.org/W123",
            "doi": "https://doi.org/10.1234/example",
            "title": "Public views about electric cars",
            "publication_year": 2025,
            "abstract_inverted_index": {"People": [0], "support": [1], "electric": [2], "cars": [3]},
            "authorships": [{"author": {"display_name": "A. Researcher"}}],
            "open_access": {"is_oa": True, "oa_status": "gold", "oa_url": "https://example.org/paper"},
            "best_oa_location": {"landing_page_url": "https://example.org/paper", "pdf_url": "https://example.org/paper.pdf"},
            "primary_location": {"source": {"display_name": "Example Journal"}},
            "locations": [{"landing_page_url": "https://example.org/paper", "pdf_url": "https://example.org/paper.pdf", "is_oa": True, "license": "cc-by"}],
            "type": "article",
            "cited_by_count": 12,
        }]
    }
    records = OpenAlexAdapter.parse_works(payload)

    assert len(records) == 1
    assert records[0].abstract == "People support electric cars"
    assert records[0].authors == ["A. Researcher"]
    assert records[0].doi == "10.1234/example"
    assert records[0].raw_metadata["is_oa"] is True
    assert records[0].raw_metadata["content_status"] == "abstract"


def test_search_uses_bounded_openalex_request(monkeypatch):
    captured = {}

    class FakeResponse:
        def raise_for_status(self):
            return None

        def json(self):
            return {"results": [{
                "id": "https://openalex.org/W1",
                "title": "Electric car attitudes",
                "abstract_inverted_index": {"Electric": [0], "cars": [1]},
            }]}

    class FakeClient:
        def __init__(self, **kwargs):
            captured["client"] = kwargs

        async def __aenter__(self):
            return self

        async def __aexit__(self, *args):
            return None

        async def get(self, url, params):
            captured["url"] = url
            captured["params"] = params
            return FakeResponse()

    monkeypatch.setattr("app.sources.providers.openalex.httpx.AsyncClient", FakeClient)
    adapter = OpenAlexAdapter()
    records = asyncio.run(adapter.search(SourceQuery(query="electric cars", limit=75)))

    assert len(records) == 1
    assert captured["params"]["per-page"] == 75
    assert "abstract_inverted_index" in captured["params"]["select"]
    assert captured["client"]["timeout"] == 20.0
