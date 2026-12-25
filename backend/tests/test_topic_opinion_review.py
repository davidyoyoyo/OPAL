import asyncio

from app.ai.schemas import EvidenceInterpretation
from app.main import _review_source_abstracts
from app.services.research import classify_relevance, is_topic_relevant
from app.sources.base import RawSourceItem


def test_topical_food_article_is_counted_without_becoming_opinion_evidence():
    article = RawSourceItem(
        provider="journal",
        provider_record_id="article-1",
        url="https://example.org/pizza-dough",
        title="Pizza dough fermentation and shelf life",
        abstract="This paper studies fermentation and the texture of pizza dough.",
    )

    assert is_topic_relevant("How many people like pizza?", article)
    assert classify_relevance("How many people like pizza?", article) is None


def test_unrelated_article_is_not_topically_relevant():
    article = RawSourceItem(
        provider="journal",
        provider_record_id="article-2",
        url="https://example.org/solar",
        title="Solar panel efficiency in winter",
        abstract="A technical study of photovoltaic cells.",
    )

    assert not is_topic_relevant("How many people like pizza?", article)


def test_ai_review_requires_a_verbatim_quote_before_retaining_an_opinion():
    class FakeAI:
        async def interpret_evidence(self, text, context):
            if context["source_id"] == "journal:opinion":
                return EvidenceInterpretation(
                    evidence_type="qualitative_opinion",
                    topic="pizza",
                    sentiment="positive",
                    exact_evidence_quote="I love pizza",
                    summary="A respondent expresses a positive preference.",
                    confidence=0.95,
                )
            return EvidenceInterpretation(
                evidence_type="contextual_information",
                topic="pizza",
                summary="Technical information about pizza dough.",
                confidence=0.98,
            )

    sources = [
        {
            "source_id": "journal:technical",
            "title": "Pizza dough fermentation",
            "url": "https://example.org/technical",
            "topic_relevance": "relevant",
            "abstract": "This paper studies pizza dough fermentation.",
            "opinion_status": "awaiting_content_review",
        },
        {
            "source_id": "journal:opinion",
            "title": "Food preferences",
            "url": "https://example.org/opinion",
            "topic_relevance": "relevant",
            "abstract": "One participant said: I love pizza.",
            "opinion_status": "awaiting_content_review",
        },
    ]

    opinions, summary = asyncio.run(
        _review_source_abstracts("What do people think about pizza?", sources, FakeAI())
    )

    assert len(opinions) == 1
    assert opinions[0]["text"] == "I love pizza"
    assert opinions[0]["person_count_status"] == "not_established"
    assert sources[0]["opinion_status"] == "no_opinion_found"
    assert sources[1]["opinion_status"] == "opinion_found"
    assert summary["abstracts_reviewed"] == 2
