from __future__ import annotations

from collections import Counter
from io import BytesIO
from typing import Any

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


def _sheet(workbook: Workbook, title: str, headers: list[str]):
    ws = workbook.create_sheet(title)
    ws.append(headers)
    ws.freeze_panes = "A2"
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
    """Create a data-first XLSX report; source links are kept in the final sheet."""
    wb = Workbook()
    dashboard = wb.active
    dashboard.title = "Research dashboard"

    query = _text(report.get("query"))
    meta = report.get("metadata") or {}
    counts = report.get("counts") or report.get("report_counts") or {}
    review = report.get("source_opinion_review") or {}
    source_items = list(report.get("sources") or [])
    survey_items = list(report.get("survey_results") or [])
    discussion_items = list(report.get("discussion_results") or [])
    opinions_items = list(report.get("opinions") or [])
    distributions = report.get("discussion_distribution")
    if distributions is None:
        distributions = (report.get("discussion_analysis") or {}).get("stance_distribution", [])
    distributions = distributions or []

    dashboard.append(["OPAL | Research data report", ""])
    dashboard.append(["Research question", query])
    dashboard.append(["Generated at", _text(meta.get("generated_at"))])
    dashboard.append(["Search mode", _text(meta.get("search_mode"))])
    dashboard.append(["Coverage", _text(meta.get("coverage_note"))])
    dashboard.append(["", ""])
    dashboard.append(["Key research metrics", "Value"])
    metric_rows = [
        ("Sources discovered", counts.get("sources_discovered")),
        ("Sources screened", counts.get("sources_reviewed", counts.get("candidate_records_screened"))),
        ("Topic-relevant sources", counts.get("topic_relevant_sources")),
        ("Sources with opinion evidence", counts.get("sources_with_opinions", review.get("opinion_sources_found"))),
        ("Opinion statements extracted", counts.get("opinion_statements", review.get("opinion_statements_found"))),
        ("Distinct people/respondents established", counts.get("distinct_people_known")),
        ("Abstracts reviewed by AI", review.get("abstracts_reviewed")),
        ("Abstract review failures", review.get("abstracts_failed")),
        ("Survey result records", len(survey_items)),
        ("Public discussion posts retrieved", len(discussion_items)),
        ("Opinion evidence records", len(opinions_items)),
        ("Source links", len(source_items)),
    ]
    for label, value in metric_rows:
        dashboard.append([label, value])

    dashboard.append(["", ""])
    dashboard.append(["How to read these results", ""])
    dashboard.append(["Sources screened", "Metadata screening does not mean the full source text was read."])
    dashboard.append(["Opinion evidence", "An extracted statement classified as an opinion and tied to retrieved source text."])
    dashboard.append(["Distinct people", "Only counted when the available evidence supports identifying distinct respondents or people."])
    dashboard.append(["Discussion percentages", "Describe only the retrieved and classifiable public-post sample; they are not population estimates."])
    dashboard.append(["Survey percentages", "Reported and calculated values remain separate and retain their original denominator."])
    dashboard.append(["Missing values", "Blank values mean the source did not provide enough information; OPAL does not fill them with estimates."])

    surveys = _sheet(wb, "Survey results", [
        "Study", "Question wording", "Population", "Geography", "Field dates",
        "Sample size (n)", "Answer option", "Stance", "Response count",
        "Reported percentage", "Calculated percentage", "Denominator (base n)",
        "Source URL", "Method notes",
    ])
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

    discussion = _sheet(wb, "Discussion sample", [
        "Stance", "Post count", "Percentage", "Dataset definition",
    ])
    for item in distributions:
        discussion.append([
            _text(item.get("stance")), item.get("count"), item.get("percentage"),
            _text(item.get("dataset_note")),
        ])

    opinions = _sheet(wb, "Opinion evidence", [
        "Evidence ID", "Source ID", "Source title", "Source URL", "Original text / excerpt",
        "English translation", "Stance", "Opinion target", "Confidence", "Evidence unit",
        "Person count status", "Context / explanation",
    ])
    for item in opinions_items:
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
    for item in discussion_items:
        discussion_posts.append([
            _text(item.get("id")), _text(item.get("platform")),
            _text(item.get("published_at")), _text(item.get("text")),
            _text(item.get("source_url")), item.get("relevant"),
            _text(item.get("stance")), item.get("analysis_confidence"),
            _text(item.get("analysis_summary")),
        ])

    # The dashboard charts are built only from supplied, traceable counts.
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
        dashboard.add_chart(chart, "D2")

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
        chart.title = "Survey response distribution (one question)"
        chart.y_axis.title = "Answer option"
        chart.x_axis.title = "Percentage"
        chart.add_data(Reference(surveys, min_col=10, max_col=11, min_row=1, max_row=len(survey_items) + 1), titles_from_data=True)
        chart.set_categories(Reference(surveys, min_col=7, min_row=2, max_row=len(survey_items) + 1))
        chart.height = 7
        chart.width = 13
        dashboard.add_chart(chart, "D17")

    opinion_statuses = Counter(
        _text(item.get("opinion_status"))
        for item in source_items
        if item.get("opinion_status")
    )
    if opinion_statuses:
        status_sheet = _sheet(wb, "Source review counts", ["Opinion review status", "Source count"])
        for status, count in sorted(opinion_statuses.items()):
            status_sheet.append([status, count])
        chart = BarChart()
        chart.type = "bar"
        chart.style = 12
        chart.title = "Source opinion-review outcomes"
        chart.y_axis.title = "Review outcome"
        chart.x_axis.title = "Sources"
        chart.add_data(Reference(status_sheet, min_col=2, min_row=1, max_row=status_sheet.max_row), titles_from_data=True)
        chart.set_categories(Reference(status_sheet, min_col=1, min_row=2, max_row=status_sheet.max_row))
        chart.height = 7
        chart.width = 13
        dashboard.add_chart(chart, "D32")

    # Sources are deliberately last and contain links only, with duplicates removed.
    links: list[str] = []
    seen: set[str] = set()

    def add_link(value: Any) -> None:
        url = _text(value).strip()
        if url and url not in seen:
            seen.add(url)
            links.append(url)

    for item in source_items:
        add_link(item.get("url"))
        add_link(item.get("pdf_url"))
    for item in survey_items:
        add_link(item.get("source_url"))
    for item in discussion_items:
        add_link(item.get("source_url"))
    for item in opinions_items:
        add_link(item.get("source_url"))

    sources = _sheet(wb, "Sources", ["Source link"])
    for url in links:
        cell = sources.cell(row=sources.max_row + 1, column=1, value=url)
        cell.hyperlink = url
        cell.style = "Hyperlink"

    for ws in wb.worksheets:
        _finish_sheet(ws)

    output = BytesIO()
    wb.save(output)
    return output.getvalue()
