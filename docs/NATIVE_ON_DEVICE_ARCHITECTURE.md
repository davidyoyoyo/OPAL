# Native On-Device OPAL Architecture

Status: implementation plan for `feature/native-on-device-ai`

## Product decision

OPAL should be a native macOS and iOS application with internet-connected research retrieval and on-device AI analysis. It must not require users to install Ollama, start a terminal process, configure API keys, or pay for AI inference.

The app owns the complete setup lifecycle: runtime selection, model download, checksum verification, updates, storage, recovery, and cleanup. The user should not need to manage model files or launch a separate service.

The AI provider must be replaceable behind one app-owned interface. Search connectors, document extraction, evidence validation, statistics, and report generation must remain separate from the model implementation.

## OS compatibility policy

Broad compatibility is a core requirement. Do not make the app require the newest OS merely to use the newest AI runtime.

The repository currently declares:
- iOS deployment target: **17.0**
- macOS deployment target: **14.0**
- Swift language mode: **5**

Keep these minimum deployment targets for now. Do not raise them until every dependency and the full app have been checked against the proposed new floor. Newer frameworks must be isolated behind compile-time module checks and runtime availability checks.

The compatibility matrix is:

| Platform | Preferred AI path | Fallback |
|---|---|---|
| iOS 26+ on a device where Apple's model reports available | Apple Foundation Models | OPAL-managed local model |
| macOS 26+ on a device where Apple's model reports available | Apple Foundation Models | OPAL-managed local model |
| iOS 17–25 | OPAL-managed local model | Retrieval and deterministic analysis without AI if the device cannot run a supported model |
| macOS 14–25 | OPAL-managed local model | Retrieval and deterministic analysis without AI if the device cannot run a supported model |

Apple Foundation Models must be referenced only in code guarded by `canImport(FoundationModels)` and availability annotations/checks for iOS 26 and macOS 26. Check `SystemLanguageModel.default.availability` at runtime; OS version and device model alone do not prove that the model is ready. Respect its runtime context-size information and chunk long documents accordingly.

Do not assume a particular model variant, memory budget, language, region, or model readiness from a device name. If Apple reports unavailable, automatically select the OPAL-managed local model when the device can run it. Do not silently fall back to a hosted AI service.

The current Xcode project uses Swift 5 mode. Keep new code compatible with that mode unless the project is deliberately migrated and validated.

## Key discovery: Apple Foundation Models should be the first-choice runtime

Use Apple's `FoundationModels` framework through `SystemLanguageModel` when available.

Reasons:
- It is a native Swift API available to both macOS and iOS apps.
- Its on-device model is managed by the operating system, so OPAL does not need to bundle or separately download model weights for this path.
- It supports guided/structured generation using Swift types, which fits OPAL's evidence-extraction schemas.
- Local inference does not require an OPAL API key or per-request provider bill.

Use only the on-device model path for the default private/local experience. Do not silently route to Private Cloud Compute or another hosted model.

### Availability and constraints

- The app must check `SystemLanguageModel.default.availability` at runtime.
- Availability depends on hardware, OS version, region, language settings, available storage, and whether Apple's model has finished preparing/downloading.
- Apple updates the system model over OS releases. Prompt behavior and output quality can therefore change; retain extraction tests and schema validation.
- Context size is finite and varies by device/model/OS. Read the runtime context-size value where available and process documents in chunks.
- Apple Intelligence language support is not universal. Test English and Romanian separately. Never assume that the Apple model supports Romanian just because the OS supports Romanian; if the required language is unavailable or quality is inadequate, use the multilingual fallback.
- A supported device may still report the model as unavailable. Provide a clear state and a fallback path.

Official references:
- https://developer.apple.com/documentation/foundationmodels
- https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models
- https://developer.apple.com/documentation/foundationmodels/generating-swift-data-structures-with-guided-generation
- https://support.apple.com/ro-ro/121115

## OPAL-managed local model runtime

The fallback is an embedded native inference runtime, initially evaluating llama.cpp with GGUF models on both macOS and iOS.

OPAL should:
- download model data into its own Application Support storage, not ask the user to install a runtime;
- show model size, required free space, progress, pause/cancel, retry, and verification state;
- pin model revisions and verify SHA-256 before activation;
- keep model licences and attribution with the installed model;
- update models safely without deleting the last working version first;
- retain a working model if an update fails;
- offer a clear storage-management action to remove optional model files;
- select a model profile based on platform capabilities and available memory;
- resume or safely restart interrupted downloads;
- never download executable code as a substitute for the signed app runtime.

Do not lock the app to the original 0.6B / approximately 429 MB candidate. That was only a small initial benchmark candidate, not an accepted quality target. The user prioritizes reliable research extraction over minimizing storage. Benchmark multilingual models in multiple sizes and quantizations (including several-billion-parameter options) for accuracy, context, speed, memory pressure, and storage on the actual M2 MacBook Air (8 GB) and iPhone 17 Pro. Choose a suitable default for each device class; do not assume one model size is appropriate for both.

A larger model may require several GB of storage and substantial RAM. Explain this before download and make setup automatic after the user approves the storage/download request. The app must not claim that a model is available until checksum verification and a load test succeed.

## Shared AI contract

Create a platform-neutral Swift interface for:
- checking provider availability and reporting why it is unavailable;
- structured question interpretation;
- evidence/opinion extraction from one bounded text passage;
- public-discussion relevance and stance classification;
- evidence synthesis using only supplied, source-identified passages.

The provider returns typed candidates, not trusted facts. Every extracted quote must be checked by deterministic code against the original passage. Source IDs, URLs, dates, sample sizes, denominators, and percentages must be grounded in retrieved source material. Python/Swift deterministic code calculates statistics; the model must never invent counts or percentages.

## Current repository constraints

The current branch `feature/research-engine-overhaul` contains:
- a Python FastAPI research engine;
- a macOS app that bundles and launches that Python engine as a child process;
- a Cloudflare-only Python AI provider;
- Cloudflare credentials stored in a macOS Keychain settings view;
- a shared SwiftUI iOS target, but no equivalent local Python engine on iOS.

The current iOS target calls an HTTPS API configured through `OPAL_API_BASE_URL`; no deployed service is part of this repository. Therefore, adding an on-device model alone will not make the complete iOS app independent. The long-term architecture needs a shared native research core, or an explicitly designed platform-compatible engine layer, so both apps can run retrieval, document processing, AI analysis, verification, and reporting independently.

Do not delete the working Python backend during the migration. Keep the existing macOS path working until the native path has feature parity and tests.

## Implementation progress

The current branch now contains:
- a shared Swift AI provider contract;
- an Apple Foundation Models adapter behind `canImport(FoundationModels)` and iOS/macOS 26 availability checks, with runtime readiness and language checks;
- llama.cpp through the pinned `llama.swift` 3.0.0 package;
- a native llama.cpp inference adapter using GGUF model files;
- a checksum-pinned Qwen3 4B Q4_K_M candidate for macOS at an immutable Hugging Face revision (approximately 2.5 GB; Apache-2.0);
- a smaller Qwen3 1.7B Q4_K_M candidate for iOS (approximately 1.28 GB; Apache-2.0), also pinned to an immutable revision and SHA-256;
- an Application Support model store that verifies SHA-256 before activation and checks available storage before downloading (3 GB reserve for the Mac profile, 2 GB for the iOS profile);
- a loopback-only Swift HTTP bridge on macOS, with a Python provider adapter so the existing Python research pipeline can call native local inference;
- an independent first-stage iOS research engine that searches Crossref and OpenAlex, deduplicates scholarly records, retrieves bounded text from selected OpenAlex-marked open-access PDFs with PDFKit (25 MB hard download cap, at most 12 pages and 16,000 extracted characters per PDF), falls back to indexed abstracts when full text is unavailable, reviews source passages with the on-device model, and returns a data-first research payload;
- deterministic verification of each extracted iOS finding/opinion quote against the retrieved source passage (open-access PDF text or abstract), including checks that reported percentages and sample sizes actually appear in the quoted text;
- explicit iOS report counts for retrieved full-text sources versus abstract-only sources, reviewed versus unreviewed sources, uncertain relevance, and verified evidence, with source coverage notes that disclose bounded PDF extraction and fallback behavior;
- iOS AI review coverage records attempted/successful/failed batches, missing model results, and verified-source counts; an incomplete batch is reported as partial/incomplete rather than silently marked completed;
- iOS source details display the actual passage excerpt only when the model reviewed that record, and distinguish open-access PDF text from abstract text; unreviewed sources are not mislabeled as reviewed;
- deterministic iOS report distributions for publication year and verified evidence type are rendered as native charts; chart values are derived from retrieved study metadata and quote-verified evidence, not generated percentages;
- cross-study iOS synthesis now receives only exact quote-verified findings, survey results, and qualitative opinions (not contextual/irrelevant records or model-generated summaries); the overview and every key point must cite valid source IDs from that verified set;
- iOS report evidence fields display the exact matched source quotation rather than an AI-generated paraphrase, so generated summaries cannot be mistaken for source text;
- GDELT DOC 2.0 news discovery on iOS, retaining only nonempty-title HTTPS records and deduplicating by URL; headlines and links remain unreviewed metadata rather than opinion evidence, and discovered-source counts reflect only the valid retained records;
- a visible percentage/progress indicator for managed model downloads, shared across the app UI;
- bounded automatic retries for transient model-download network failures, with cancellation respected and failed partial downloads never installed;
- native iOS JSON report export while native Excel generation is still pending;
- a Python test that rejects non-loopback AI endpoints;
- Xcode target membership for the model store, llama.cpp runtime, and providers on both app targets.

The complete macOS app build and iOS device-SDK build both passed on the latest implementation checkpoint `e3d4d636`; backend tests also passed on that checkpoint. The workflow is being extended to publish a macOS testing app and an unsigned iOS device app bundle. The macOS artifact can be tested after download; the iOS bundle still requires signing with the user's Apple development team before it can be installed on a physical iPhone. Neither platform has yet passed a real physical-device inference and end-to-end research run. The iOS report excludes model-extracted findings, opinions, and survey rows unless the exact quote matches the retrieved abstract; reported percentages and sample sizes must also be present in that quote. The iOS engine is independent of a hosted OPAL research service for its initial scholarly and news-discovery workflow, but it does not yet have source parity with the Mac engine.

Still incomplete:
- iOS support for public discussions, survey registries, broad full-text retrieval beyond selected open-access PDFs, and the complete Mac evidence pipeline (GDELT headline/link discovery is implemented, but article bodies are not fetched or analyzed);
- native iOS Excel export;
- explicit user-facing pause/cancel controls and robust background/resume behavior (transient network failures now receive up to three automatic attempts; interrupted downloads safely restart on the next attempt rather than resuming byte-for-byte);
- on-device memory/performance benchmarks and English/Romanian extraction quality tests;
- full end-to-end verification of local inference and research on both physical devices.

The iOS build workflow targets a physical-device SDK because the selected upstream llama.cpp XCFramework does not include an iOS Simulator slice. The project deployment floors remain iOS 17 and macOS 14.

## Implementation phases

### Phase 0 — inspect and protect
- Work only on `feature/native-on-device-ai`, based on `feature/research-engine-overhaul`.
- Preserve the existing UI, report ordering, research connectors, and tests.
- Do not edit user-local Xcode workspace state or overwrite local project-file changes.
- Preserve current iOS 17 / macOS 14 deployment targets until compatibility is verified.
- Record baseline build/test status before migration.

### Phase 1 — shared native AI foundation
- Add a shared Swift AI provider contract.
- Implement an Apple Foundation Models adapter with compile-time and runtime availability checks.
- Add an extraction test corpus with known source passages and expected fields.
- Verify exact-quote matching and reject unsupported/invalid claims.
- Add a provider status model for ready, downloading/not-ready, unsupported device/OS/language, and failure.

### Phase 2 — app-managed fallback
- Integrate llama.cpp as a native library for macOS and iOS.
- Implement app-managed model download, checksum verification, version pinning, progress, cancellation, retry, and deletion.
- Benchmark multilingual candidate models at multiple sizes and quantizations on the actual target devices before selecting defaults.
- Keep model weights outside the app executable bundle in Application Support.
- Ensure older supported OS versions can use this fallback without importing Foundation Models.

### Phase 3 — connect research pipeline
- Replace the Cloudflare-only dependency with the provider contract.
- Initially bridge the Mac Python pipeline to the native provider without exposing a network listener beyond loopback.
- Expand document retrieval and full-text extraction; the current AI review primarily sees abstracts.
- Preserve provenance and deterministic validation.
- Do not report "zero opinions" when the content was not available or not reviewed.

### Phase 4 — native cross-platform research engine
- Move source orchestration, HTTP adapters, document parsing, deduplication, evidence validation, statistics, and report models into shared native code.
- Port and test connectors incrementally.
- Keep the existing Python engine as a temporary compatibility path until parity is demonstrated.
- Ensure iOS research is performed by the device itself; do not make iOS merely a remote viewer for the Mac.

### Phase 5 — acceptance tests
- Build on the minimum supported OS versions as well as current OS versions.
- Mac M2 / 8 GB: availability, latency, memory pressure, thermal behavior, storage.
- iPhone 17 Pro: availability, latency, memory pressure, background interruption/resume, storage.
- English and Romanian document samples, clearly distinguishing model unavailability from low-confidence extraction.
- Known survey passages with exact wording, sample size, denominators, and percentages.
- Negative samples where no opinion exists.
- Repeated-source and repeated-quote cases.
- No unsupported claim or percentage may reach the final report.

## Non-goals

- No required Cloudflare, OpenAI, Anthropic, or other paid AI provider.
- No silent cloud fallback.
- No Ollama installation or user-managed terminal process.
- No assumption that the AI model can crawl the internet itself.
- No claim that local AI is unlimited in RAM, context, battery, or processing time.
