# OPAL research report workbook

The XLSX export is an evidence ledger, not just a chart export.

## Sheets

- **Overview:** question, run metadata, coverage note and separate counts for sources, opinion-bearing sources, extracted statements and identifiable respondent counts.
- **Sources:** one row per source record actually discovered/reviewed, including sources where no opinion was found.
- **Opinion evidence:** one row per extracted opinion statement, linked to its source. Original text and translation remain separate.
- **Survey results:** question-level aggregate results, with reported percentage, OPAL-calculated percentage and denominator in separate columns.
- **Discussion sample:** descriptive stance counts for the retrieved public-post sample. This is not a representative population estimate.

## Counting rules

A source can be topic-relevant without containing an opinion. Such a source remains in the Sources sheet with `opinion_status=none_found`; it does not enter an opinion denominator.

A document, a statement and a person are different units. Multiple statements from one author do not automatically represent multiple people. The distinct-person count stays blank unless the source provides a defensible way to establish it.

Survey distributions and public-discussion classifications are never pooled. Survey percentages require a question-specific denominator. Discussion percentages describe only the retrieved and classifiable platform sample.

The exporter does not infer percentages. It writes only values supplied by the validated research pipeline.
