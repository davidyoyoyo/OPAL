from io import BytesIO

from openpyxl import load_workbook

from app.reports.workbook import build_report_workbook


def test_workbook_keeps_reviewed_sources_separate_from_opinions():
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
                "opinion_status": "none_found",
            }
        ],
        "opinions": [],
    }

    content = build_report_workbook(payload)
    workbook = load_workbook(BytesIO(content), data_only=True)

    overview = workbook["Overview"]
    assert overview["B8"].value == 12
    assert overview["B11"].value == 3
    assert overview["B12"].value == 7
    assert overview["B13"].value is None

    source = workbook["Sources"]
    assert source.max_row == 2
    assert source["I2"].value == "none_found"
    assert workbook["Opinion evidence"].max_row == 1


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


def test_discussion_chart_is_built_only_from_supplied_counts():
    payload = {
        "query": "Public discussion",
        "discussion_distribution": [
            {"stance": "support", "count": 6, "percentage": 60.0},
            {"stance": "oppose", "count": 4, "percentage": 40.0},
        ],
    }
    workbook = load_workbook(BytesIO(build_report_workbook(payload)))
    assert len(workbook["Overview"]._charts) == 1
    assert workbook["Discussion sample"]["B2"].value == 6



def test_workbook_groups_domains_and_exports_raw_discussion_posts():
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
    }
    workbook = load_workbook(BytesIO(build_report_workbook(payload)), data_only=True)

    domains = workbook["Source domains"]
    assert domains.max_row == 2
    assert domains["A2"].value == "news.example.org"
    assert domains["B2"].value == 2
    assert domains["C2"].value == 1

    posts = workbook["Discussion posts"]
    assert posts["D2"].value == "I prefer oat milk."
    assert posts["G2"].value == "support"
