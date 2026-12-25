from __future__ import annotations

from datetime import datetime
import re

import httpx

from app.sources.base import RawSourceItem, SourceAdapter, SourceQuery


class GDELTNewsAdapter(SourceAdapter):
    """Discover recent public news articles through GDELT DOC 2.0.

    GDELT returns article metadata and URLs, not the full article text. OPAL
    therefore records these as news leads until a permitted content fetcher
    has actually retrieved and screened the article.
    """

    name = "gdelt_news"
    description = "Recent public news articles indexed by GDELT (rolling three-month window)"
    endpoint = "https://api.gdeltproject.org/api/v2/doc/doc"

    _STOPWORDS = {
        "about", "after", "also", "and", "are", "can", "could", "did", "does",
        "for", "from", "how", "many", "much", "people", "person", "percentage",
        "percent", "the", "what", "with", "like", "likes", "love", "loves",
        "prefer", "prefers", "think", "thinks", "opinion", "opinions", "view",
        "views", "support", "supports", "everyone", "anyone", "public",
    }

    def __init__(self, timeout_seconds: float = 18.0, cache_ttl: float = 300.0) -> None:
        self.timeout_seconds = timeout_seconds
        self.cache_ttl = cache_ttl
        self._cache: dict[str, tuple[float, list[RawSourceItem]]] = {}

    @classmethod
    def build_query(cls, value: str) -> str:
        terms = [
            token for token in re.findall(r"[A-Za-z0-9][A-Za-z0-9'-]*", value)
            if token.casefold() not in cls._STOPWORDS
        ]
        # GDELT's query parser supports phrase/OR operators; a plain AND-style
        # keyword query is safer than inventing synonyms that may change intent.
        return " ".join(terms[:12])

    @staticmethod
    def _parse_date(value: str) -> int | None:
        for pattern in ("%Y%m%dT%H%M%SZ", "%Y%m%d%H%M%S"):
            try:
                return datetime.strptime(value, pattern).year
            except (TypeError, ValueError):
                continue
        return None

    @classmethod
    def parse_articles(cls, payload: dict, limit: int = 50) -> list[RawSourceItem]:
        records: list[RawSourceItem] = []
        seen_urls: set[str] = set()
        for article in payload.get("articles", [])[:limit]:
            url = str(article.get("url") or "").strip()
            title = str(article.get("title") or "").strip()
            if not url.startswith(("https://", "http://")) or not title:
                continue
            canonical = url.split("#", 1)[0]
            if canonical in seen_urls:
                continue
            seen_urls.add(canonical)
            seen_date = str(article.get("seendate") or "")
            records.append(RawSourceItem(
                provider=cls.name,
                provider_record_id=canonical,
                url=canonical,
                title=title[:1000],
                publication_year=cls._parse_date(seen_date),
                raw_metadata={
                    "seen_date": seen_date or None,
                    "domain": article.get("domain"),
                    "language": article.get("language"),
                    "source_country": article.get("sourcecountry"),
                    "evidence_role": "news_context",
                    "content_status": "metadata_only",
                },
            ))
        return records

    async def search(self, request: SourceQuery) -> list[RawSourceItem]:
        query = self.build_query(request.query)
        if not query:
            return []
        cache_key = f"{query.casefold()}|{min(request.limit, 100)}"
        now = datetime.now().timestamp()
        cached = self._cache.get(cache_key)
        if cached and now - cached[0] < self.cache_ttl:
            return list(cached[1])

        params = {
            "query": query,
            "mode": "ArtList",
            "format": "json",
            "maxrecords": min(request.limit, 100),
            "timespan": "3m",
            "sort": "HybridRel",
        }
        headers = {"User-Agent": "OPALResearch/0.1 (public news metadata discovery)"}
        async with httpx.AsyncClient(timeout=self.timeout_seconds, headers=headers) as client:
            response = await client.get(self.endpoint, params=params)
            response.raise_for_status()
            content_type = response.headers.get("content-type", "").lower()
            if "json" not in content_type:
                raise RuntimeError("GDELT returned a non-JSON response for the article search.")
            payload = response.json()

        records = self.parse_articles(payload, request.limit)
        self._cache[cache_key] = (now, records)
        return list(records)
