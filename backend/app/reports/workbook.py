from __future__ import annotations

from io import BytesIO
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

    summary.append(["OPAL research report", ""])
    summary.append(["Research question", query])
    summary.append(["Generated at", _text(meta.get("generated_at"))])
    summary.append(["Search mode", _text(meta.get("search_mode"))])
    summary.append(["Coverage note", _text(meta.get("coverage_note"))])
    summary.append(["", ""])
    summary.append(["Research coverage", "Count"])
    count_rows = [
        ("Sources discovered", "sources_discovered"),
        ("Sources reviewed", "sources_reviewed"),
        ("Topic-relevant sources", "topic_relevant_sources"),
        ("Sources with usable opinion evidence", "sources_with_opinions"),
        ("Opinion statements extracted", "opinion_statements"),
        ("Distinct people/respondents established", "distinct_people_known"),
    ]
    for label, key in count_rows:
        summary.append([label, counts.get(key)])
    summary.append(["", ""])
    summary.append(["Interpretation rules", ""])
    summary.append(["Source reviewed", "A source inspected by OPAL; it is not automatically an opinion or a person."])
    summary.append(["Opinion evidence", "A statement classified as an actual opinion about the requested topic."])
    summary.append(["Distinct people", "Only populated when source evidence supports deduplication of people."])
    summary.append(["Percentages", "Only shown when a valid denominator and eligible dataset are supplied."])

    sources = _sheet(wb, "Sources", [
        "Source ID", "Title", "Domain", "URL", "Source type", "Published",
        "Review status", "Topic relevance", "Opinion status", "Notes",
    ])
    for item in report.get("sources", []):
        url = _text(item.get("url"))
        sources.append([
            _text(item.get("source_id")), _text(item.get("title")),
            _text(item.get("domain") or _domain(url)), url,
            _text(item.get("source_type")), _text(item.get("published_at")),
            _text(item.get("review_status")), _text(item.get("topic_relevance")),
            _text(item.get("opinion_status")), _text(item.get("notes")),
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

    surveys = _sheet(wb, "Survey results", [
        "Study", "Question wording", "Population", "Geography", "Field dates",
        "Sample size (n)", "Answer option", "Stance", "Response count",
        "Reported percentage", "Calculated percentage", "Denominator (base n)",
        "Source URL", "Method notes",
    ])
    for item in report.get("survey_results", []):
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
    if len(discussion_distribution := distributions) > 0:
        chart = BarChart()
        chart.type = "bar"
        chart.style = 10
        chart.title = "Stance in retrieved discussion sample"
        chart.y_axis.title = "Stance"
        chart.x_axis.title = "Posts"
        chart.add_data(Reference(discussion, min_col=2, min_row=1, max_row=len(discussion_distribution) + 1), titles_from_data=True)
        chart.set_categories(Reference(discussion, min_col=1, min_row=2, max_row=len(discussion_distribution) + 1))
        chart.height = 7
        chart.width = 13
        summary.add_chart(chart, "D2")

    for ws in wb.worksheets:
        _finish_sheet(ws)

    output = BytesIO()
    wb.save(output)
    return output.getvalue()
