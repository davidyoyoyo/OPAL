import asyncio

from app.services.research import run_research
from app.sources.base import RawSourceItem


class FakeAdapter:
    name = "fake-journal"

    async def search(self, request):
        return [
            RawSourceItem(
                provider=self.name,
                provider_record_id="pizza-paper",
                url="https://example.org/pizza-paper",
                title="Pizza dough fermentation",
                abstract="This paper studies the fermentation of pizza dough.",
            )
        ]


class FakeRegistry:
    def get_all(self):
        return [FakeAdapter()]


def test_topical_source_is_kept_in_review_ledger_without_being_opinion_evidence():
    result = asyncio.run(run_research("How many people like pizza?", FakeRegistry()))

    assert result["candidate_records_screened"] == 1
    assert result["relevant_source_records"] == 0
    assert result["report_counts"]["sources_discovered"] == 1
    assert result["report_counts"]["topic_relevant_sources"] == 1
    assert result["report_counts"]["sources_with_opinions"] == 0
    assert result["sources"][0]["opinion_status"] == "awaiting_content_review"
