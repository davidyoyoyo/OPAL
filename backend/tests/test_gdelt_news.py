import asyncio

import httpx

from app.sources.base import SourceQuery
from app.sources.providers.gdelt_news import GDELTNewsAdapter


def test_gdelt_query_removes_opinion_question_filler():
    assert GDELTNewsAdapter.build_query("How many people like electric cars?") == "electric cars"


def test_gdelt_parser_keeps_article_metadata_without_fabricating_body_text():
    payload = {
        "articles": [
            {
                "url": "https://news.example/story",
                "title": "Public debate about electric cars",
                "seendate": "20261225T120000Z",
                "domain": "news.example",
                "language": "English",
                "sourcecountry": "US",
            },
            {
                "url": "https://news.example/story#top",
                "title": "Duplicate URL fragment",
            },
            {
                "url": "javascript:alert(1)",
                "title": "Invalid URL",
            },
        ]
    }

    records = GDELTNewsAdapter.parse_articles(payload, limit=10)

    assert len(records) == 1
    assert records[0].url == "https://news.example/story"
    assert records[0].title == "Public debate about electric cars"
    assert records[0].publication_year == 2026
    assert records[0].abstract is None
    assert records[0].raw_metadata["content_status"] == "metadata_only"


def test_gdelt_search_uses_bounded_recent_article_request(monkeypatch):
    captured = {}

    class FakeResponse:
        headers = {"content-type": "application/json"}

        def raise_for_status(self):
            return None

        def json(self):
            return {"articles": [{
                "url": "https://news.example/a",
                "title": "Electric vehicle debate",
                "seendate": "20261225T120000Z",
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

    monkeypatch.setattr("app.sources.providers.gdelt_news.httpx.AsyncClient", FakeClient)
    adapter = GDELTNewsAdapter()
    records = asyncio.run(adapter.search(SourceQuery(query="people like electric vehicles", limit=80)))

    assert len(records) == 1
    assert captured["params"]["mode"] == "ArtList"
    assert captured["params"]["format"] == "json"
    assert captured["params"]["maxrecords"] == 80
    assert captured["params"]["timespan"] == "3m"
    assert captured["client"]["timeout"] == 18.0
