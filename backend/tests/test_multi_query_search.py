import asyncio

from app.services.research import run_research
from app.sources.base import RawSourceItem, SourceAdapter, SourceQuery
from app.sources.registry import SourceRegistry


class FakeSearchAdapter(SourceAdapter):
    name = "fake_web"
    description = "Test search adapter"

    def __init__(self):
        self.queries = []

    async def search(self, request: SourceQuery) -> list[RawSourceItem]:
        self.queries.append((request.query, request.limit))
        return [
            RawSourceItem(
                provider=self.name,
                provider_record_id="same-page",
                url="https://example.org/pizza-survey#results",
                title="Pizza preference survey",
                abstract="A survey of consumers found that 70% of respondents liked pizza.",
                raw_metadata={"content_status": "search_snippet"},
            )
        ]


def test_research_fans_out_queries_and_deduplicates_same_result():
    adapter = FakeSearchAdapter()
    registry = SourceRegistry()
    registry.register(adapter)

    result = asyncio.run(run_research(
        "How many people like pizza?",
        registry,
        search_query="pizza",
        search_queries=[
            "pizza preference survey",
            "pizza popularity poll",
            "pizza preference survey",
        ],
        limit=10,
    ))

    assert [query for query, _ in adapter.queries] == [
        "pizza preference survey",
        "pizza popularity poll",
    ]
    assert all(limit == 5 for _, limit in adapter.queries)
    assert result["search_queries"] == [
        "pizza preference survey",
        "pizza popularity poll",
    ]
    assert result["raw_records_found"] == 1
    assert result["report_counts"]["sources_discovered"] == 1


def test_research_falls_back_to_original_query_when_no_variants_are_supplied():
    adapter = FakeSearchAdapter()
    registry = SourceRegistry()
    registry.register(adapter)

    result = asyncio.run(run_research(
        "How many people like pizza?",
        registry,
        search_query="pizza",
        limit=20,
    ))

    assert adapter.queries == [("pizza", 20)]
    assert result["search_queries"] == ["pizza"]
