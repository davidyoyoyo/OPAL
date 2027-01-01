import asyncio
import logging
from collections import Counter
from datetime import datetime, timezone

from fastapi import FastAPI, HTTPException
from fastapi.responses import StreamingResponse
from io import BytesIO
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel, Field
from typing import Literal

from app.core.config import settings
from app.services.research import is_prevalence_question, run_research
from app.services.synthesis import build_extractive_synthesis
from app.services.survey_research import run_survey_search
from app.services.discussion_research import run_discussion_search
from app.sources.survey_base import SurveyQuery
from app.sources.survey_registry import survey_registry
from app.sources.discussion_base import DiscussionQuery
from app.sources.discussion_registry import discussion_registry
from app.sources.registry import source_registry
from app.sources.providers.crossref import CrossrefAdapter
from app.sources.providers.eurostat import EurostatAdapter
from app.sources.providers.bluesky import BlueskyAdapter
from app.sources.providers.gdelt_news import GDELTNewsAdapter
from app.sources.providers.openalex import OpenAlexAdapter
from app.ai.schemas import AIInterpretationError
from app.ai.service import create_ai_service_from_env
from app.reports.workbook import build_report_workbook


logger = logging.getLogger(__name__)

app = FastAPI(title=settings.app_name, version=settings.api_version)
app.add_middleware(
    CORSMiddleware,
    allow_origins=["http://localhost:3000", "http://127.0.0.1:3000"],
    allow_credentials=False,
    allow_methods=["GET", "POST"],
    allow_headers=["Content-Type"],
)

# Each evidence family has its own registry and validation rules.
source_registry.register(CrossrefAdapter())
source_registry.register(EurostatAdapter())
source_registry.register(GDELTNewsAdapter())
source_registry.register(OpenAlexAdapter())
discussion_registry.register(BlueskyAdapter())


class ResearchRequest(BaseModel):
    question: str = Field(min_length=5, max_length=1000)
    mode: Literal["quick", "deep"] = "deep"


class EvidenceInterpretationRequest(BaseModel):
    text: str = Field(min_length=20, max_length=8000)
    source_context: dict = Field(default_factory=dict)


class ReportExportRequest(BaseModel):
    report: dict = Field(default_factory=dict)


def _configured_ai_service():
    try:
        service = create_ai_service_from_env()
    except ValueError as exc:
        raise HTTPException(status_code=503, detail="AI processing is not configured correctly.") from exc
    if service is None:
        raise HTTPException(status_code=503, detail="AI processing is not enabled.")
    return service


def _validated_synthesis(ai_synthesis, source_passages: list[dict]) -> dict:
    """Reject model-generated citations that do not point to supplied records."""
    valid_ids = {str(item.get("source_id", "")) for item in source_passages}
    output = ai_synthesis.model_dump()
    overview_ids = [
        source_id for source_id in output.get("overview_source_ids", [])
        if source_id in valid_ids
    ]
    if not overview_ids:
        raise AIInterpretationError("Synthesis overview did not cite a retrieved source.")
    safe_points = []
    for point in output.get("key_points", []):
        source_ids = [source_id for source_id in point.get("source_ids", []) if source_id in valid_ids]
        if source_ids:
            safe_points.append({**point, "source_ids": source_ids})
    if not safe_points:
        raise AIInterpretationError("Synthesis did not return any source-backed key points.")
    output["overview_source_ids"] = overview_ids
    output["key_points"] = safe_points
    output["mode"] = "ai_synthesis"
    return output


def _analyse_discussions(question: str, records: list[dict], batch) -> tuple[list[dict], dict]:
    """Validate AI labels and calculate descriptive sample statistics in Python."""
    valid_ids = {str(item.get("id", "")) for item in records}
    labels = {}
    for label in batch.interpretations:
        if label.id in valid_ids and label.id not in labels:
            labels[label.id] = label

    enriched = []
    for record in records:
        label = labels.get(str(record.get("id", "")))
        enriched.append({
            **record,
            "relevant": label.relevant if label else None,
            "stance": label.stance if label else "unclear",
            "analysis_summary": label.summary if label else "",
            "analysis_confidence": label.confidence if label else None,
        })

    relevant_labels = [
        label for label in labels.values()
        if label.relevant and label.confidence >= 0.55
    ]
    classifiable = [
        label for label in relevant_labels
        if label.stance != "unclear"
    ]
    counts = Counter(label.stance for label in classifiable)
    denominator = len(classifiable)
    distribution = [
        {
            "stance": stance,
            "count": count,
            "percentage": round(count / denominator * 100, 1) if denominator >= 10 else None,
        }
        for stance, count in sorted(counts.items())
    ]
    return enriched, {
        "status": "completed" if denominator >= 10 else "insufficient_sample",
        "sampled_posts": len(records),
        "relevant_posts": len(relevant_labels),
        "classified_posts": denominator,
        "stance_distribution": distribution,
        "note": (
            "Percentages describe only the retrieved, relevant and classifiable public posts in this "
            "Bluesky search sample. They are not a representative estimate of the general population. "
            "The sample is shaped by platform use, search ranking, language, time and who chooses to post."
            + (" Fewer than 10 classifiable posts were available, so OPAL shows counts only and suppresses percentages." if denominator < 10 else "")
        ),
    }


def _normalise_quote(value: str) -> str:
    return " ".join(value.casefold().split())


async def _review_source_abstracts(question: str, sources: list[dict], ai_service, *, limit: int = 20) -> tuple[list[dict], dict]:
    """Use AI to distinguish actual opinions from topical mentions in abstracts.

    The AI is only allowed to nominate an exact quote. Python verifies that the
    quote occurs in the retrieved abstract before retaining it as evidence.
    """
    candidates = [
        item for item in sources
        if item.get("topic_relevance") == "relevant" and item.get("abstract")
    ][:max(1, min(limit, 100))]
    if not candidates:
        for item in sources:
            if item.get("topic_relevance") == "relevant":
                item["opinion_status"] = "no_abstract_available"
        return [], {
            "status": "no_abstracts",
            "abstracts_reviewed": 0,
            "abstracts_failed": 0,
            "abstract_review_limit": max(1, min(limit, 100)),
            "opinion_sources_found": 0,
            "opinion_statements_found": 0,
            "note": "No topic-relevant source abstracts were available for AI review.",
        }
    semaphore = asyncio.Semaphore(3)

    async def review(item: dict):
        async with semaphore:
            context = {
                "source_id": item.get("source_id"),
                "source_title": item.get("title"),
                "source_url": item.get("url"),
                "publication_year": item.get("published_at"),
                "evidence_level": "abstract",
                "research_question": question,
            }
            return await ai_service.interpret_evidence(item["abstract"][:6000], context)

    responses = await asyncio.gather(
        *(review(item) for item in candidates),
        return_exceptions=True,
    )
    opinions: list[dict] = []
    reviewed = 0
    failed = 0
    opinion_source_ids: set[str] = set()

    for item, response in zip(candidates, responses):
        if isinstance(response, Exception):
            item["opinion_status"] = "review_failed"
            failed += 1
            continue

        reviewed += 1
        quote = (response.exact_evidence_quote or "").strip()
        quote_is_verbatim = bool(
            quote and _normalise_quote(quote) in _normalise_quote(item["abstract"])
        )
        is_opinion = (
            response.evidence_type in {"qualitative_opinion", "survey_result"}
            and response.confidence >= 0.65
            and quote_is_verbatim
        )
        if is_opinion:
            item["opinion_status"] = "opinion_found"
            opinion_source_ids.add(str(item["source_id"]))
            opinions.append({
                "evidence_id": f'{item["source_id"]}:abstract:{len(opinions) + 1}',
                "source_id": item["source_id"],
                "source_title": item.get("title", ""),
                "source_url": item.get("url", ""),
                "text": quote,
                "translation": "",
                "stance": (
                    response.stance
                    if response.stance != "not_applicable"
                    else response.sentiment
                ),
                "target": response.topic or "",
                "confidence": response.confidence,
                "evidence_unit": "abstract_excerpt",
                "person_count_status": "not_established",
                "context": response.summary,
            })
        elif response.evidence_type in {"contextual_information", "research_finding", "irrelevant"}:
            item["opinion_status"] = "no_opinion_found"
        else:
            item["opinion_status"] = "uncertain"

    for item in sources:
        if item.get("topic_relevance") == "relevant" and not item.get("abstract"):
            item["opinion_status"] = "no_abstract_available"

    return opinions, {
        "status": "completed" if reviewed and not failed else ("partial_failure" if reviewed else "failed"),
        "abstracts_reviewed": reviewed,
        "abstracts_failed": failed,
        "abstract_review_limit": max(1, min(limit, 100)),
        "opinion_sources_found": len(opinion_source_ids),
        "opinion_statements_found": len(opinions),
        "note": (
            "Only high-confidence classifications with a quote verified against the retrieved abstract "
            "are retained. Abstract-level evidence is not a substitute for reading the full article, "
            "and it does not establish how many distinct people expressed the opinion."
        ),
    }


@app.get("/health")
async def health() -> dict[str, str]:
    return {"status": "ok", "service": settings.app_name}


@app.get("/sources")
async def list_sources() -> dict:
    return {
        "scholarly_sources": source_registry.public_catalog(),
        "survey_sources": survey_registry.public_catalog(),
        "discussion_sources": discussion_registry.public_catalog(),
    }


@app.post("/research")
async def research(request: ResearchRequest) -> dict:
    question = request.question.strip()
    if not question:
        raise HTTPException(status_code=422, detail="Question cannot be empty.")

    # Interpret the question first. The concise topic guides provider retrieval,
    # while relevance checks and all evidence claims retain the original wording.
    ai_service = None
    plan = None
    ai_configuration_status = "not_configured"
    try:
        ai_service = create_ai_service_from_env()
        if ai_service is not None:
            ai_configuration_status = "configured"
            plan = await ai_service.interpret_question(question)
    except Exception:
        ai_configuration_status = "partial_failure"

    retrieval_topic = plan.topic if plan is not None else question
    is_deep = request.mode == "deep"
    source_limit = 100 if is_deep else 20
    survey_limit = 30 if is_deep else 10
    discussion_limit = 40 if is_deep else 15
    abstract_review_limit = 20 if is_deep else 6
    discussion_review_limit = 25 if is_deep else 10

    research_result, survey_search, discussion_search = await asyncio.gather(
        run_research(
            question,
            source_registry,
            search_query=retrieval_topic,
            **({"search_queries": plan.search_queries} if plan and plan.search_queries else {}),
            limit=source_limit,
        ),
        run_survey_search(SurveyQuery(question=question, limit=survey_limit), survey_registry),
        run_discussion_search(
            DiscussionQuery(question=question, topic=retrieval_topic, limit=discussion_limit),
            discussion_registry,
        ),
    )
    result = research_result
    result["metadata"] = {
        "generated_at": datetime.now(timezone.utc).isoformat(),
        "search_mode": request.mode,
        "coverage_note": (
            "Deep mode searched up to 100 records per scholarly connector, 30 survey records, "
            "and 40 public discussion posts per connector. This is a bounded search, not an exhaustive crawl."
            if is_deep else
            "Quick mode searched up to 20 records per scholarly connector, 10 survey records, "
            "and 15 public discussion posts per connector. Use Deep mode for broader retrieval."
        ),
    }
    result["search_mode"] = request.mode
    findings = result.get("findings", [])
    result["evidence_synthesis"] = build_extractive_synthesis(question, findings)

    result["survey_results"] = survey_search["results"]
    result["survey_source_failures"] = survey_search["source_failures"]
    result["survey_data_status"] = {
        "status": survey_search["status"],
        "sources_searched": survey_search["sources_searched"],
        "message": (
            "No question-level survey repository is currently connected. Crossref provides scholarly "
            "publication metadata and Eurostat currently discovers statistical datasets; neither "
            "connector supplies original public-opinion question distributions here. Eurobarometer's "
            "published aggregate XLSX files are the leading candidate, but their dataset licences and "
            "question-level workbook fields are still being validated. OPAL therefore shows no "
            "measured-opinion percentages for this search."
            if survey_search["status"] == "not_connected"
            else (
                "Connected survey sources were searched, but none returned a matching question-level "
                "distribution with its original wording and denominator."
                if survey_search["status"] == "no_results"
                else "Question-level survey results were retrieved from the connected survey sources."
            )
        ),
    }

    result["discussion_results"] = discussion_search["results"]
    result["discussion_sources_searched"] = discussion_search["sources_searched"]
    result["discussion_source_failures"] = discussion_search["source_failures"]
    result["discussion_analysis"] = {
        "status": "not_configured" if ai_service is None else "not_attempted",
        "sampled_posts": len(discussion_search["results"]),
        "relevant_posts": 0,
        "classified_posts": 0,
        "stance_distribution": [],
        "note": (
            "Public posts are expressions from a platform sample, not a population survey. "
            "Configure OPAL's AI provider to classify relevance and stance; no percentages are inferred."
        ),
    }

    if plan is not None:
        result["research_plan"] = plan.model_dump()

    result["ai_processing"] = {
        "status": ai_configuration_status,
        "question_interpretation": "completed" if plan is not None else "unavailable",
        "synthesis": "not_attempted",
        "discussion_analysis": "not_attempted",
    }

    if ai_service is None:
        # Retrieval is useful on its own. AI is an optional interpretation layer,
        # not a prerequisite for starting a search or exporting its raw evidence.
        result["ai_processing"]["discussion_analysis"] = "not_configured"
        result["source_opinion_review"] = {
            "status": "not_configured",
            "abstracts_reviewed": 0,
            "abstracts_failed": 0,
            "abstract_review_limit": 20,
            "opinion_sources_found": 0,
            "opinion_statements_found": 0,
            "note": "Raw sources and public posts were retrieved, but opinion classification requires an AI provider. No opinion labels or percentages were inferred.",
        }
        result["ai_processing"]["source_opinion_review"] = "not_configured"
        result["discussion_analysis"]["status"] = (
            "awaiting_ai_classification" if discussion_search["results"] else "no_results"
        )
        result["discussion_analysis"]["note"] += (
            " Configure an AI provider to classify these posts; the raw retrieved posts remain available."
        )
    else:
        try:
            abstract_opinions, abstract_review = await _review_source_abstracts(
                question, result.get("sources", []), ai_service, limit=abstract_review_limit
            )
            result["opinions"] = abstract_opinions
            result["source_opinion_review"] = abstract_review
            if result.get("report_counts") is not None:
                result["report_counts"]["sources_with_opinions"] = abstract_review["opinion_sources_found"]
                result["report_counts"]["opinion_statements"] = abstract_review["opinion_statements_found"]
            result["ai_processing"]["source_opinion_review"] = abstract_review["status"]
        except Exception:
            logger.exception("Source abstract opinion review failed")
            result["source_opinion_review"] = {
                "status": "failed",
                "abstracts_reviewed": 0,
                "note": "The abstract opinion review failed; no opinion evidence was added.",
            }
            result["ai_processing"]["source_opinion_review"] = "failed"

        discussion_records = discussion_search["results"]
        if discussion_records:
            try:
                batch = await ai_service.interpret_discussions(
                    question,
                    [{"id": item["id"], "text": item["text"][:600]} for item in discussion_records[:discussion_review_limit]],
                )
                enriched, analysis = _analyse_discussions(question, discussion_records, batch)
                result["discussion_results"] = enriched
                result["discussion_analysis"] = analysis
                result["ai_processing"]["discussion_analysis"] = "completed"
            except Exception:
                result["discussion_analysis"]["status"] = "partial_failure"
                result["discussion_analysis"]["note"] += " AI classification failed for this request."
                result["ai_processing"]["discussion_analysis"] = "partial_failure"
        else:
            result["discussion_analysis"]["status"] = "no_results"
            result["ai_processing"]["discussion_analysis"] = "no_posts_to_classify"

    synthesis_findings = (
        [item for item in findings if item.get("evidence_role") == "explanatory_context"]
        if is_prevalence_question(question) else findings
    )
    if ai_service is None:
        result["ai_processing"]["synthesis"] = "not_configured"
    elif synthesis_findings:
        source_passages = [
            {
                "source_id": str(item.get("id") or item.get("source_url") or item.get("source_title") or ""),
                "source_title": item.get("source_title"),
                "source_url": item.get("source_url"),
                "publication_year": item.get("publication_year"),
                "passage": str(item.get("evidence_text") or item.get("summary") or "")[:2500],
                "evidence_level": item.get("evidence_level"),
                "evidence_role": item.get("evidence_role"),
            }
            for item in synthesis_findings[:20]
        ]
        try:
            synthesis = await ai_service.synthesize_evidence(question, source_passages)
            result["evidence_synthesis"] = _validated_synthesis(synthesis, source_passages)
            result["ai_processing"]["synthesis"] = "completed"
        except Exception:
            logger.exception("AI evidence synthesis failed")
            result["ai_processing"]["synthesis"] = "partial_failure"
    elif findings and is_prevalence_question(question):
        result["ai_processing"]["synthesis"] = "no_explanatory_studies"
    else:
        result["ai_processing"]["synthesis"] = "no_abstracts_to_synthesize"

    return result


@app.post("/reports/export")
async def export_report(request: ReportExportRequest):
    """Export a completed research result as a traceable XLSX evidence ledger."""
    try:
        content = build_report_workbook(request.report)
    except Exception as exc:
        logger.exception("Could not build research workbook")
        raise HTTPException(status_code=422, detail="The supplied research result could not be exported.") from exc

    return StreamingResponse(
        BytesIO(content),
        media_type="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
        headers={"Content-Disposition": 'attachment; filename="opal-research-report.xlsx"'},
    )


@app.post("/ai/interpret-question")
async def interpret_question(request: ResearchRequest) -> dict:
    service = _configured_ai_service()
    try:
        result = await service.interpret_question(request.question.strip())
        return result.model_dump()
    except AIInterpretationError as exc:
        logger.error("AI question interpretation failed: %s", exc)
        raise HTTPException(status_code=502, detail="The AI provider could not interpret the question. Check the backend terminal for the provider error.") from exc


@app.post("/ai/interpret-evidence")
async def interpret_evidence(request: EvidenceInterpretationRequest) -> dict:
    service = _configured_ai_service()
    try:
        result = await service.interpret_evidence(request.text, request.source_context)
        return result.model_dump()
    except AIInterpretationError as exc:
        raise HTTPException(status_code=502, detail="The AI provider could not interpret the evidence.") from exc
