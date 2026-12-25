from __future__ import annotations

import os
import time

import httpx

from app.sources.base import RawSourceItem, SourceAdapter, SourceQuery


class OpenAlexAdapter(SourceAdapter):
    """Search OpenAlex scholarly works and reconstruct their indexed abstracts."""

    name = "openalex"
    description = "Scholarly works, authors, open-access locations and abstracts indexed by OpenAlex"
    endpoint = "https://api.openalex.org/works"

    def __init__(self, timeout_seconds: float = 20.0, cache_ttl: float = 1800.0) -> None:
        self.timeout_seconds = timeout_seconds
        self.cache_ttl = cache_ttl
        self._cache: dict[str, tuple[float, list[RawSourceItem]]] = {}

    @staticmethod
    def reconstruct_abstract(index: dict | None) -> str | None:
        if not isinstance(index, dict) or not index:
            return None
        positioned: dict[int, str] = {}
        for word, positions in index.items():
            if not isinstance(word, str) or not isinstance(positions, list):
                continue
            for position in positions:
                if isinstance(position, int) and position >= 0:
                    positioned.setdefault(position, word)
        if not positioned:
            return None
        return " ".join(positioned[key] for key in sorted(positioned))

    @classmethod
    def parse_works(cls, payload: dict, limit: int = 100) -> list[RawSourceItem]:
        records: list[RawSourceItem] = []
        seen: set[str] = set()
        for work in payload.get("results", [])[:limit]:
            title = str(work.get("title") or "").strip()
            work_id = str(work.get("id") or "").strip()
            doi_url = str(work.get("doi") or "").strip()
            doi = doi_url.removeprefix("https://doi.org/").removeprefix("http://doi.org/") or None
            if not title or not (doi or work_id):
                continue
            identity = (doi or work_id).casefold()
            if identity in seen:
                continue
            seen.add(identity)

            authors = []
            for authorship in work.get("authorships") or []:
                author = (authorship.get("author") or {}).get("display_name")
                if author:
                    authors.append(str(author))

            best = work.get("best_oa_location") or {}
            primary = work.get("primary_location") or {}
            source = primary.get("source") or {}
            landing_url = best.get("landing_page_url") or primary.get("landing_page_url")
            pdf_url = best.get("pdf_url")
            locations = []
            for location in work.get("locations") or []:
                loc = {
                    "landing_page_url": location.get("landing_page_url"),
                    "pdf_url": location.get("pdf_url"),
                    "is_oa": location.get("is_oa"),
                    "license": location.get("license"),
                }
                if any(loc.values()):
                    locations.append(loc)

            records.append(RawSourceItem(
                provider=cls.name,
                provider_record_id=work_id or doi,
                url=doi_url if doi_url.startswith("http") else (landing_url or work_id),
                title=title[:1000],
                abstract=cls.reconstruct_abstract(work.get("abstract_inverted_index")),
                doi=doi,
                publication_year=work.get("publication_year"),
                authors=authors[:50],
                identifiers={"openalex_id": work_id} if work_id else {},
                raw_metadata={
                    "type": work.get("type"),
                    "cited_by_count": work.get("cited_by_count"),
                    "is_oa": (work.get("open_access") or {}).get("is_oa"),
                    "oa_status": (work.get("open_access") or {}).get("oa_status"),
                    "oa_license": (work.get("open_access") or {}).get("oa_url"),
                    "pdf_url": pdf_url,
                    "primary_source": source.get("display_name"),
                    "oa_locations": locations,
                    "content_status": "abstract" if work.get("abstract_inverted_index") else "metadata_only",
                },
            ))
        return records

    async def search(self, request: SourceQuery) -> list[RawSourceItem]:
        query = " ".join(request.query.split()).strip()
        if not query:
            return []
        limit = min(request.limit, 100)
        cache_key = f"{query.casefold()}|{limit}"
        now = time.monotonic()
        cached = self._cache.get(cache_key)
        if cached and now - cached[0] < self.cache_ttl:
            return list(cached[1])

        params = {
            "search": query,
            "per-page": limit,
            "select": (
                "id,doi,title,publication_year,authorships,abstract_inverted_index,"
                "primary_location,best_oa_location,locations,open_access,type,cited_by_count"
            ),
        }
        mailto = os.getenv("OPAL_OPENALEX_MAILTO", "").strip()
        if mailto:
            params["mailto"] = mailto
        headers = {"User-Agent": "OPALResearch/0.1 (scholarly evidence discovery)"}
        async with httpx.AsyncClient(timeout=self.timeout_seconds, headers=headers) as client:
            response = await client.get(self.endpoint, params=params)
            response.raise_for_status()
            payload = response.json()

        records = self.parse_works(payload, limit)
        self._cache[cache_key] = (now, records)
        return list(records)
