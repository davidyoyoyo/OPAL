from __future__ import annotations

from collections import defaultdict
from io import BytesIO
import json
from typing import Any
from urllib.parse import urlparse

from openpyxl import Workbook
from openpyxl.chart import BarChart, Reference
from openpyxl.styles import Alignment, Font, PatternFill
from openpyxl.utils import get_column_letter


def _text(value: Any) -> str:
    if value is None:
        return ""
    if isinstance(value, (dict, list)):
        return str(value)
    return str(value)


def _domain(url: str) -> str:
    try:
        return (urlparse(url).hostname or "").removeprefix("www.")
    except ValueError:
        return ""


def _sheet(workbook: Workbook, title: str, headers: list[str]):
    ws = workbook.create_sheet(title)
    ws.append(headers)
    ws.freeze_panes = "A2"
    ws.auto_filter.ref = "A1:A1"
    for cell in ws[1]:
        cell.font = Font(bold=True, color="FFFFFF")
        cell.fill = PatternFill("solid", fgColor="24476B")
        cell.alignment = Alignment(wrap_text=True, vertical="center")
    ws.row_dimensions[1].height = 30
    return ws


def _finish_sheet(ws) -> None:
    if ws.max_row > 1 and ws.max_column > 1:
        ws.auto_filter.ref = ws.dimensions
    for column in ws.columns:
        letter = get_column_letter(column[0].column)
        values = [len(str(cell.value or "")) for cell in column[:200]]
        width = min(max(max(values, default=10) + 2, 12), 52)
        ws.column_dimensions[letter].width = width
    for row in ws.iter_rows(min_row=2):
        for cell in row:
            cell.alignment = Alignment(vertical="top", wrap_text=True)


def build_report_workbook(report: dict[str, Any]) -> bytes:
    """Create a traceable XLSX report. Percentages are never inferred here."""
    wb = Workbook()
    summary = wb.active
    summary.title = "Overview"

    query = _text(report.get("query"))
    meta = report.get("metadata") or {}
    counts = report.get("counts") or report.get("report_counts") or {}
    review = report.get("source_opinion_review") or {}
    source_items = list(report.get("sources") or [])
    source_detail_limit = 500

    summary.append(["OPAL research report", ""])
    summary.append(["Research question", query])
    summary.append(["Generated at", _text(meta.get("generated_at"))])
    summary.append(["Search mode", _text(meta.get("search_mode"))])
    summary.append(["Coverage note", _text(meta.get("coverage_note"))])
    summary.append(["", ""])
    summary.append(["Research coverage", "Count"])
    count_rows = [
        ("Sources discovered", "sources_discovered"),
        ("Sources metadata-screened", "sources_reviewed"),
        ("Topic-relevant sources", "topic_relevant_sources"),
        ("Sources with usable opinion evidence", "sources_with_opinions"),
        ("Opinion statements extracted", "opinion_statements"),
        ("Distinct people/respondents established", "distinct_people_known"),
        ("Abstracts reviewed by AI", None),
        ("Abstract review failures", None),
        ("Source records in detailed URL list", None),
        ("Distinct source domains", None),
    ]
    for label, key in count_rows:
        if key == "sources_reviewed":
            value = counts.get(key, counts.get("candidate_records_screened"))
        elif key == "Abstracts reviewed by AI":
            value = review.get("abstracts_reviewed")
        elif key == "Abstract review failures":
            value = review.get("abstracts_failed")
        elif key == "Source records in detailed URL list":
            value = min(len(source_items), source_detail_limit)
        elif key == "Distinct source domains":
            value = len({_domain(_text(item.get("url"))) for item in source_items if _domain(_text(item.get("url")))})
        else:
            value = counts.get(key) if key else None
        summary.append([label, value])
    summary.append(["", ""])
    summary.append(["Source URL detail", f"Up to {source_detail_limit} source records are listed individually. The Source domains sheet summarizes all source records."])
    summary.append(["Interpretation rules", ""])
    summary.append(["Source reviewed", "A source whose metadata was screened; this does not mean its full text was read."])
    summary.append(["Opinion evidence", "A statement classified as an actual opinion about the requested topic and tied to source text."])
    summary.append(["Distinct people", "Only populated when source evidence supports deduplication of people."])
    summary.append(["Percentages", "Only shown when a valid denominator and eligible dataset are supplied."])

    domains: dict[str, list[dict]] = defaultdict(list)
    for item in source_items:
        url = _text(item.get("url"))
        domain = _text(item.get("domain")) or _domain(url) or "unknown"
        domains[domain].append(item)

    domain_sheet = _sheet(wb, "Source domains", [
        "Domain", "Source records", "Sources with opinion evidence", "Representative source title", "Representative URL",
    ])
    for domain, records in sorted(domains.items(), key=lambda pair: (-len(pair[1]), pair[0])):
        representative = records[0]
        domain_sheet.append([
            domain,
            len(records),
            sum(1 for item in records if item.get("opinion_status") == "opinion_found"),
            _text(representative.get("title")),
            _text(representative.get("url")),
        ])

    sources = _sheet(wb, "Sources", [
        "Source ID", "Title", "Domain", "URL", "Source type", "Published",
        "Review status", "Topic relevance", "Opinion status", "Content status",
        "Access status", "Licence", "PDF URL", "Abstract", "Raw provider metadata JSON", "Notes",
    ])
    prioritized_sources = sorted(
        source_items,
        key=lambda item: (
            item.get("opinion_status") != "opinion_found",
            item.get("topic_relevance") != "relevant",
            _text(item.get("title")).casefold(),
        ),
    )
    for item in prioritized_sources[:source_detail_limit]:
        url = _text(item.get("url"))
        sources.append([
            _text(item.get("source_id")), _text(item.get("title")),
            _text(item.get("domain") or _domain(url)), url,
            _text(item.get("source_type")), _text(item.get("published_at")),
            _text(item.get("review_status")), _text(item.get("topic_relevance")),
            _text(item.get("opinion_status")), _text(item.get("content_status")),
            _text(item.get("access_status")), _text(item.get("license")),
            _text(item.get("pdf_url")), _text(item.get("abstract")),
            json.dumps(item.get("raw_metadata") or {}, ensure_ascii=False, sort_keys=True),
            _text(item.get("notes")),
        ])

    opinions = _sheet(wb, "Opinion evidence", [
        "Evidence ID", "Source ID", "Source title", "Source URL", "Original text / excerpt",
        "English translation", "Stance", "Opinion target", "Confidence", "Evidence unit",
        "Person count status", "Context / explanation",
    ])
    for item in report.get("opinions", []):
        opinions.append([
            _text(item.get("evidence_id")), _text(item.get("source_id")),
            _text(item.get("source_title")), _text(item.get("source_url")),
            _text(item.get("text")), _text(item.get("translation")),
            _text(item.get("stance")), _text(item.get("target")),
            item.get("confidence"), _text(item.get("evidence_unit")),
            _text(item.get("person_count_status")), _text(item.get("context")),
        ])

    discussion_posts = _sheet(wb, "Discussion posts", [
        "Post ID", "Platform", "Published", "Text", "URL", "Relevant",
        "Stance", "Classification confidence", "Analysis summary",
    ])
    for item in report.get("discussion_results", []):
        discussion_posts.append([
            _text(item.get("id")), _text(item.get("platform")),
            _text(item.get("published_at")), _text(item.get("text")),
            _text(item.get("source_url")), item.get("relevant"),
            _text(item.get("stance")), item.get("analysis_confidence"),
            _text(item.get("analysis_summary")),
        ])

    surveys = _sheet(wb, "Survey results", [
        "Study", "Question wording", "Population", "Geography", "Field dates",
        "Sample size (n)", "Answer option", "Stance", "Response count",
        "Reported percentage", "Calculated percentage", "Denominator (base n)",
        "Source URL", "Method notes",
    ])
    survey_items = list(report.get("survey_results") or [])
    for item in survey_items:
        surveys.append([
            _text(item.get("study_title")), _text(item.get("question")),
            _text(item.get("population")), _text(item.get("geography")),
            _text(item.get("field_dates")), item.get("sample_size"),
            _text(item.get("answer_option")), _text(item.get("stance")),
            item.get("response_count"), item.get("reported_percentage"),
            item.get("calculated_percentage"), item.get("base_n"),
            _text(item.get("source_url")), _text(item.get("method_notes")),
        ])

    distributions = report.get("discussion_distribution")
    if distributions is None:
        distributions = (report.get("discussion_analysis") or {}).get("stance_distribution", [])
    distributions = distributions or []
    discussion = _sheet(wb, "Discussion sample", [
        "Stance", "Post count", "Percentage", "Dataset definition",
    ])
    for item in distributions:
        discussion.append([
            _text(item.get("stance")), item.get("count"), item.get("percentage"),
            _text(item.get("dataset_note")),
        ])

    # Charts are descriptive and remain separate from survey measurements.
    if distributions:
        chart = BarChart()
        chart.type = "bar"
        chart.style = 10
        chart.title = "Stance in retrieved discussion sample"
        chart.y_axis.title = "Stance"
        chart.x_axis.title = "Posts"
        chart.add_data(Reference(discussion, min_col=2, min_row=1, max_row=len(distributions) + 1), titles_from_data=True)
        chart.set_categories(Reference(discussion, min_col=1, min_row=2, max_row=len(distributions) + 1))
        chart.height = 7
        chart.width = 13
        summary.add_chart(chart, "D2")

    # Only chart survey options together when they belong to one question/wave.
    survey_groups = {
        (
            item.get("study_title"), item.get("question"), item.get("geography"),
            item.get("field_dates"), item.get("base_n"),
        )
        for item in survey_items
    }
    if survey_items and len(survey_groups) == 1 and any(
        item.get("reported_percentage") is not None or item.get("calculated_percentage") is not None
        for item in survey_items
    ):
        chart = BarChart()
        chart.type = "bar"
        chart.style = 11
        chart.title = "Survey response distribution (single question)"
        chart.y_axis.title = "Answer option"
        chart.x_axis.title = "Percentage"
        chart.add_data(Reference(surveys, min_col=10, max_col=11, min_row=1, max_row=len(survey_items) + 1), titles_from_data=True)
        chart.set_categories(Reference(surveys, min_col=7, min_row=2, max_row=len(survey_items) + 1))
        chart.height = 7
        chart.width = 13
        summary.add_chart(chart, "D18")

    for ws in wb.worksheets:
        _finish_sheet(ws)

    output = BytesIO()
    wb.save(output)
    return output.getvalue()
