# Native On-Device OPAL Architecture

Status: implementation plan for `feature/native-on-device-ai`

## Product decision

OPAL should be a native macOS and iOS application with internet-connected research retrieval and on-device AI analysis. It must not require users to install Ollama, start a terminal process, configure API keys, or pay for AI inference.

The AI provider must be replaceable behind one app-owned interface. Search connectors, document extraction, evidence validation, statistics, and report generation must remain separate from the model implementation.

## Key discovery: Apple Foundation Models should be the first-choice runtime

Use Apple's `FoundationModels` framework through `SystemLanguageModel` when available.

Reasons:
- It is a native Swift API available to both macOS and iOS apps.
- Its on-device model is managed by the operating system, so OPAL does not need to bundle or separately download model weights.
- It supports guided/structured generation using Swift types, which fits OPAL's evidence-extraction schemas.
- It supports tool calling and text understanding.
- Local inference does not require an OPAL API key or per-request provider bill.

Use only `SystemLanguageModel` for the default private/local path. Do not silently route to Private Cloud Compute or another hosted model.

### Availability and constraints

- The app must check `SystemLanguageModel.default.availability` at runtime. Do not assume that a device model is ready just because the hardware is compatible.
- Availability depends on hardware, OS version, region, language settings, available storage, and whether Apple's model has finished preparing/downloading.
- Apple updates the system model over OS releases. Prompt behavior and output quality can therefore change; retain extraction tests and schema validation.
- Context size is finite and varies by device/model/OS. Read the runtime context-size value where available and process documents in chunks.
- Apple Intelligence language support is not universal. The current supported-language list does not include Romanian. OPAL must not assume Apple Foundation Models is available for Romanian-configured devices or that Romanian document extraction is equivalent to English.
- A supported device may still report the model as unavailable. Provide a clear state and a fallback path.

Official references:
- https://developer.apple.com/documentation/foundationmodels
- https://developer.apple.com/documentation/foundationmodels/detecting-available-apple-foundation-models
- https://developer.apple.com/documentation/foundationmodels/generating-swift-data-structures-with-guided-generation
- https://support.apple.com/ro-ro/121115

## Fallback runtime

Keep a second provider interface for a downloadable GGUF model executed by an embedded llama.cpp runtime.

Candidate for a low-storage fallback benchmark: Qwen3 0.6B GGUF, Apache-2.0 licensed. The upstream ggml-org repository lists a Q4_0 artifact at about 429 MB. Do not hard-code this as the final model until it passes OPAL's extraction benchmark.

- Download the model on demand into the app's Application Support storage.
- Pin the exact model revision and file, verify its SHA-256 checksum, and keep the model licence/attribution with the app.
- Never download executable code as a substitute for the signed app runtime.
- Make the fallback removable from OPAL settings to reclaim storage.
- Use the same input/output schemas as the Apple provider.

Reference:
- https://huggingface.co/ggml-org/Qwen3-0.6B-GGUF

## Shared AI contract

Create a platform-neutral Swift interface (in a shared Swift package or shared source target) for:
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

Therefore, adding an on-device model alone will not make the complete iOS app independent. The long-term architecture needs a shared native research core, or an explicitly designed platform-compatible engine layer, so both apps can run retrieval, document processing, AI analysis, verification, and reporting independently.

Do not delete the working Python backend during the migration. Keep the existing macOS path working until the native path has feature parity and tests.

## Implementation phases

### Phase 0 — inspect and protect
- Work only on `feature/native-on-device-ai`, based on `feature/research-engine-overhaul`.
- Preserve the existing UI, report ordering, research connectors, and tests.
- Do not edit user-local Xcode workspace state or overwrite local project-file changes.
- Record baseline build/test status before migration.

### Phase 1 — shared native AI foundation
- Add a shared Swift AI provider contract.
- Implement an Apple Foundation Models adapter with availability checks and structured output.
- Add an extraction test corpus with known source passages and expected fields.
- Verify exact-quote matching and reject unsupported/invalid claims.
- Add a provider status model for ready, downloading/not-ready, unsupported device/OS/language, and failure.

### Phase 2 — app-managed fallback
- Integrate llama.cpp as a native library for macOS and iOS.
- Implement signed-app-owned model download, checksum verification, version pinning, progress, cancellation, retry, and deletion.
- Benchmark candidate model sizes and quantizations before selecting the default.
- Keep local model weights outside the app executable bundle in Application Support.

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
- Mac M2 / 8 GB: availability, latency, memory pressure, battery/thermal behavior, storage.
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
