# OPAL research report workbook

The XLSX export is an evidence ledger, not just a chart export.

## API

Send the completed research response to `POST /reports/export` as:

```json
{
  "report": {
    "query": "What do people think about oat milk?",
    "sources": [],
    "opinions": [],
    "survey_results": [],
    "discussion_results": [],
    "discussion_analysis": {}
  }
}
```

The endpoint returns an Excel workbook.

## Sheets

- **Overview:** question, run metadata, coverage counts, AI abstract-review coverage and interpretation rules.
- **Source domains:** one row per domain, with the number of source records and a representative link. This keeps a large source set readable.
- **Sources:** up to 500 individually listed source records, prioritized by whether they contain opinion evidence and whether they match the topic. The domain sheet summarizes all source records.
- **Opinion evidence:** one row per extracted opinion statement, linked to its source. Original text and translation remain separate.
- **Discussion posts:** raw retrieved public posts plus their relevance and stance labels.
- **Survey results:** question-level aggregate results, with reported percentage, OPAL-calculated percentage and denominator in separate columns.
- **Discussion sample:** descriptive stance counts for the retrieved public-post sample. This is not a representative population estimate.

## Counting rules

A source can be topic-relevant without containing an opinion. For example, an article about pizza dough may be recorded as topically relevant to a question about pizza preferences, even when it does not express a preference. Such a source remains in the Sources / Source domains sheets with an appropriate opinion-review status; it does not enter an opinion denominator.

A document, a statement and a person are different units. Multiple statements from one author do not automatically represent multiple people. The distinct-person count stays blank unless the source provides a defensible way to establish it.

Survey distributions and public-discussion classifications are never pooled. Survey percentages require a question-specific denominator. Discussion percentages describe only the retrieved and classifiable platform sample.

The AI abstract review is bounded to 20 topic-relevant abstracts per search in this first implementation. It requires a high-confidence classification and an exact quote that Python verifies against the retrieved abstract. This is not full-text review. Sources without abstracts or beyond the review limit remain explicitly unreviewed for opinion content.

The exporter does not infer percentages. It writes only values supplied by the validated research pipeline.
