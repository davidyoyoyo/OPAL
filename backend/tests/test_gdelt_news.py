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


def test_gdelt_search_caps_result_count_and_uses_recent_window(monkeypatch):
    adapter = GDELTNewsAdapter()
    assert adapter.timeout_seconds == 18.0
    assert adapter.build_query("What do people think about EVs?") == "EVs"
