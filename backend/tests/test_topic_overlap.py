from app.ai.schemas import EvidenceInterpretation
from app.services.research import classify_relevance, is_topic_relevant
from app.sources.base import RawSourceItem


def test_single_generic_topic_word_does_not_make_an_article_relevant():
    article = RawSourceItem(
        provider="journal",
        provider_record_id="article-3",
        url="https://example.org/electricity",
        title="Electric vehicle charging infrastructure",
        abstract="A technical report about charging station deployment.",
    )

    assert not is_topic_relevant("How many people like electric cars?", article)
    assert classify_relevance("How many people like electric cars?", article) is None


def test_article_matching_both_topic_terms_is_kept_for_screening():
    article = RawSourceItem(
        provider="news",
        provider_record_id="article-4",
        url="https://example.org/electric-cars",
        title="Electric cars are changing consumer transport",
        abstract=None,
    )

    assert is_topic_relevant("How many people like electric cars?", article)
