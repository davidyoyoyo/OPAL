from fastapi.testclient import TestClient

import app.main as main


def test_research_route_returns_raw_results_when_ai_is_not_configured(monkeypatch):
    captured = {}

    async def fake_research(question, registry, *, search_query=None, limit=100):
        captured["source_limit"] = limit
        return {
            "status": "completed",
            "query": question,
            "findings": [],
            "sources": [{
                "source_id": "gdelt_news:https://news.example/a",
                "title": "Public debate about electric cars",
                "url": "https://news.example/a",
                "topic_relevance": "relevant",
                "opinion_status": "no_abstract_available",
            }],
            "opinions": [],
            "report_counts": {
                "sources_discovered": 1,
                "sources_reviewed": 1,
                "topic_relevant_sources": 1,
                "sources_with_opinions": 0,
                "opinion_statements": 0,
                "distinct_people_known": None,
            },
        }

    async def fake_surveys(query, registry):
        return {"status": "not_connected", "results": [], "sources_searched": [], "source_failures": []}

    async def fake_discussions(query, registry):
        return {
            "status": "completed",
            "results": [{
                "id": "post-1",
                "platform": "Bluesky",
                "text": "I support electric cars.",
                "source_url": "https://bsky.app/profile/example/post/1",
            }],
            "sources_searched": ["bluesky"],
            "source_failures": [],
        }

    monkeypatch.setattr(main, "create_ai_service_from_env", lambda: None)
    monkeypatch.setattr(main, "run_research", fake_research)
    monkeypatch.setattr(main, "run_survey_search", fake_surveys)
    monkeypatch.setattr(main, "run_discussion_search", fake_discussions)

    response = TestClient(main.app).post(
        "/research",
        json={"question": "What do people think about electric cars?", "mode": "quick"},
    )

    assert response.status_code == 200
    payload = response.json()
    assert payload["status"] == "completed"
    assert len(payload["sources"]) == 1
    assert len(payload["discussion_results"]) == 1
    assert payload["source_opinion_review"]["status"] == "not_configured"
    assert payload["discussion_analysis"]["status"] == "awaiting_ai_classification"
    assert payload["ai_processing"]["synthesis"] == "not_configured"
    assert payload["report_counts"]["sources_discovered"] == 1
    assert payload["metadata"]["search_mode"] == "quick"
    assert captured["source_limit"] == 20
