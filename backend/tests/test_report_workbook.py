from io import BytesIO

from openpyxl import load_workbook

from app.reports.workbook import build_report_workbook


def test_workbook_is_data_first_and_keeps_source_links_last():
    payload = {
        "query": "What do people think about oat milk?",
        "counts": {
            "sources_discovered": 12,
            "sources_reviewed": 10,
            "topic_relevant_sources": 8,
            "sources_with_opinions": 3,
            "opinion_statements": 7,
            "distinct_people_known": None,
        },
        "sources": [
            {
                "source_id": "s1",
                "title": "Oat milk production",
                "url": "https://example.org/oat-milk",
                "review_status": "reviewed",
                "topic_relevance": "relevant",
                "opinion_status": "no_opinion_found",
            },
            {
                "source_id": "s2",
                "title": "Oat milk opinions",
                "url": "https://example.org/opinions",
                "opinion_status": "opinion_found",
            },
        ],
        "opinions": [],
    }

    workbook = load_workbook(BytesIO(build_report_workbook(payload)), data_only=True)

    assert workbook.sheetnames[0] == "Research dashboard"
    assert workbook.sheetnames[-1] == "Sources"
    dashboard = workbook["Research dashboard"]
    assert dashboard["B8"].value == 12
    assert dashboard["B11"].value == 3
    assert dashboard["B12"].value == 7
    assert dashboard["B13"].value is None

    sources = workbook["Sources"]
    assert sources.max_row == 3
    assert sources.max_column == 1
    assert sources["A2"].value == "https://example.org/oat-milk"
    assert sources["A3"].value == "https://example.org/opinions"


def test_workbook_keeps_reported_and_calculated_survey_percentages_separate():
    payload = {
        "query": "Public opinion",
        "survey_results": [{
            "question": "Do you support the policy?",
            "response_count": 45,
            "reported_percentage": 44.8,
            "calculated_percentage": 45.0,
            "base_n": 100,
            "source_url": "https://example.org/survey",
        }],
    }
    workbook = load_workbook(BytesIO(build_report_workbook(payload)), data_only=True)
    sheet = workbook["Survey results"]
    assert sheet["J2"].value == 44.8
    assert sheet["K2"].value == 45.0
    assert sheet["L2"].value == 100
    assert workbook["Sources"]["A2"].value == "https://example.org/survey"


def test_discussion_chart_uses_only_supplied_counts_and_is_on_dashboard():
    payload = {
        "query": "Public discussion",
        "discussion_distribution": [
            {"stance": "support", "count": 6, "percentage": 60.0},
            {"stance": "oppose", "count": 4, "percentage": 40.0},
        ],
    }
    workbook = load_workbook(BytesIO(build_report_workbook(payload)))
    assert len(workbook["Research dashboard"]._charts) == 1
    assert workbook["Discussion sample"]["B2"].value == 6


def test_workbook_exports_raw_discussion_posts_and_deduplicates_source_links():
    payload = {
        "query": "What do people think about oat milk?",
        "sources": [
            {
                "source_id": "s1",
                "title": "Oat milk article",
                "url": "https://news.example.org/oat-milk",
                "opinion_status": "no_opinion_found",
            },
            {
                "source_id": "s2",
                "title": "Another oat milk article",
                "url": "https://news.example.org/oat-milk-2",
                "opinion_status": "opinion_found",
            },
        ],
        "discussion_results": [{
            "id": "post-1",
            "platform": "Bluesky",
            "text": "I prefer oat milk.",
            "source_url": "https://bsky.app/profile/example/post/1",
            "relevant": True,
            "stance": "support",
            "analysis_confidence": 0.9,
        }],
        "opinions": [{
            "evidence_id": "e1",
            "source_url": "https://news.example.org/oat-milk",
            "text": "I prefer oat milk.",
            "stance": "support",
        }],
    }
    workbook = load_workbook(BytesIO(build_report_workbook(payload)), data_only=True)

    posts = workbook["Discussion posts"]
    assert posts["D2"].value == "I prefer oat milk."
    assert posts["G2"].value == "support"

    sources = workbook["Sources"]
    assert sources.max_row == 4
    assert sources["A2"].value == "https://news.example.org/oat-milk"
    assert sources["A3"].value == "https://news.example.org/oat-milk-2"
    assert sources["A4"].value == "https://bsky.app/profile/example/post/1"
