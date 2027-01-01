# OPAL research engine overhaul

## Objective

Turn OPAL from a small set of specialist metadata connectors into a multi-source research and statistical evidence system. The product must search broadly, retrieve usable evidence, validate what each source actually measured, calculate statistics deterministically, and produce a traceable data-first report.

The engine must never equate search-result counts, articles, posts, quotations, respondents, or people. Every count has an explicitly named unit.

## Non-negotiable evidence rules

1. **Measured opinion is separate from expressed opinion.** Survey responses can support population estimates only when the sample design, target population, question wording, denominator, geography and field dates are known. Public posts are a platform sample and cannot establish population prevalence.
2. **Direct evidence is separate from context.** A paper about pizza ingredients or food manufacturing is not evidence that people like pizza. A consumer taste test may be useful context but does not automatically represent a country's population.
3. **No unsupported global extrapolation.** A set of national surveys can support a combined estimate only for the represented populations, with compatible questions, periods, response definitions and population weights. OPAL must show country coverage and must not silently extrapolate to uncovered countries.
4. **No false precision.** Do not produce a point estimate, confidence interval or margin of error unless the required inputs and assumptions are available. If only a range or qualitative conclusion is supported, report that instead.
5. **Provenance is mandatory.** Preserve source URL, title, publisher, publication/fieldwork date, retrieval time, source type, licence/access status, original wording, denominator, transformations and the exact passage/table/cell supporting every statistic.
6. **AI interprets; code calculates.** AI may plan searches, classify evidence, extract candidate fields and explain disagreements. Python validates extracted values, performs arithmetic, and rejects incompatible pooling.
7. **Search failure is not evidence of zero.** Distinguish no results, provider unavailable, no accessible full text, no matching survey, no extractable measurement and a measured zero.

## Target architecture

### 1. Research planner

Convert the user's question into:
- intent (prevalence, comparison, trend, explanation, themes, general research);
- topic and synonyms;
- target population and geography;
- time period;
- exact requested measure;
- direct-evidence requirements;
- a set of independent search queries aimed at different evidence families.

Keep the original question unchanged for final validation. Query expansion must not broaden the subject beyond the user's intent.

### 2. Discovery layer

Use a provider-neutral search interface. Search several complementary indexes/connectors in parallel:
- general web discovery;
- academic metadata and open-access repositories;
- official statistical catalogues;
- survey/poll archives;
- government and NGO reports;
- news archives;
- public discussion APIs where access is permitted.

Record which provider answered each query, its limits, failures, timestamps and usage/cost metadata. Deduplicate canonical URLs and underlying studies without merging distinct survey waves.

No single search API is described as searching the entire internet. Search coverage is reported as the sources and limits actually queried.

### 3. Content acquisition

For discovered URLs, attempt content retrieval only where public access, provider terms, publisher terms, robots/access controls and applicable law permit it. Support HTML, PDF, CSV, XLSX and machine-readable statistical APIs.

Store a content-access decision with every record:
- retrieved / metadata-only / blocked / paywalled / login-required / unsupported / failed;
- retrieval method and timestamp;
- source licence or terms status;
- whether full text may be retained, only processed transiently, or not processed.

Do not bypass paywalls, login controls, CAPTCHAs, robots exclusions or platform rate limits.

### 4. Evidence extraction

Extract typed records rather than unstructured AI summaries.

Survey evidence should retain:
- exact question wording and response options;
- survey/dataset/wave identifiers;
- population, geography, fieldwork dates;
- sample size and question-specific base N;
- sampling method and weighting notes;
- response counts and percentages;
- whether percentages are source-reported or calculated;
- uncertainty/standard error/design effect when published;
- source page/table/variable/cell references.

Discussion evidence should retain:
- platform and post URL/ID;
- text only where retention is permitted;
- language, date and context;
- relevance and stance labels with confidence;
- a clear statement that the sample is non-representative unless a defensible sampling design says otherwise.

### 5. Statistical engine

All arithmetic is deterministic Python, not model-generated numbers.

Supported outputs should include:
- source-reported percentages;
- calculated percentages from a known question-level denominator;
- population-weighted country aggregates for covered populations;
- trend and subgroup comparisons when measures are compatible;
- meta-analysis only when compatible effect estimates and variances are available;
- confidence intervals only when survey design information supports them.

Before pooling, validate question equivalence, response-category equivalence, population, geography, time window, sampling frame, weights, overlap and denominator. Otherwise show separate results and explain why they cannot be combined.

A global estimate must state the share of the world population represented by included countries and the missing coverage. A regional/country sample must never be labelled worldwide.

### 6. Synthesis and reporting

AI writes the explanation from validated evidence records and computed statistics. Every key claim links to source evidence. Conflicting results and limitations are visible.

The report opens with findings, statistics, charts and data tables. Methodology and a plain list of source links appear after the findings. Export the underlying records and calculations to Excel.

## Provider and credential policy

- Keep credentials exclusively in the local backend environment or OS credential storage. Never place secrets in SwiftUI source, Info.plist, Git, logs, crash reports, or exported workbooks.
- Make providers optional and independently switchable. A missing key should produce a clear provider status, not a failed research request.
- Before enabling a provider, verify its current age/contract eligibility, permitted application use, storage and derived-data rights, rate limits, pricing, privacy and publisher-content restrictions.
- The developer is under 18. Do not ask them to accept contracts or create accounts where the provider requires an adult/legal contracting capacity. A parent or guardian must review and manage any provider account where permitted by that provider's terms. Do not bypass age requirements.
- Do not persist third-party full text unless the applicable licence or permission allows it. Prefer source metadata, citations, short evidence passages where permitted, and OPAL's own validated derived statistics.

## Delivery sequence

1. **Foundation:** multi-query planning, provider health/usage ledger, URL deduplication, source status taxonomy, evidence-family separation.
2. **Broad discovery:** integrate a general web-search provider only after confirming eligibility and terms; add query fan-out, domain targeting, date/language filters and budget limits.
3. **Content retrieval:** permitted HTML/PDF/table extraction with source-level access and retention controls.
4. **Measured-opinion data:** implement survey archives and official survey datasets with question-level schemas and licences. Prioritize sources with open reuse rights.
5. **Statistics:** compatible survey aggregation, population weighting, uncertainty, coverage accounting and deterministic tests.
6. **Quality evaluation:** maintain benchmark questions (including "How many people like pizza?"), expected evidence types, known failure cases and regression tests.
7. **Report and UI:** data-first report, explicit evidence strength, coverage, confidence and source links.

## Acceptance test: "How many people in the world like pizza?"

OPAL must:
- search broad web, academic, survey, official statistics and report sources with multiple query formulations;
- find direct pizza-liking surveys if they exist in accessible indexed material;
- separately label favourite-food rankings, country-specific polls, consumer taste tests and indirect cuisine-preference surveys;
- never reinterpret an Italian-cuisine result as a pizza-liking result;
- never use a convenience sample of pizza-app users as a world-representative sample;
- calculate a worldwide number only if compatible representative evidence and population coverage support it;
- otherwise provide the strongest defensible country/region estimates and say that a reliable global count is not established;
- never output zero merely because no exact survey question was found.
