# OPAL apps

OPAL shares one SwiftUI research interface between its macOS and iOS app targets. The existing Next.js website and Python API remain in the repository.

## Platform architecture today

- **macOS:** the app bundles the Python/FastAPI engine as a private executable, launches it in the background, and stops the process it started when the app quits.
- **iOS:** the same interface currently connects to a configured OPAL HTTPS research service. iOS cannot launch the bundled Python server as a child process.
- **Shared:** question entry, research results, evidence records, source links, and Excel exports use the same SwiftUI views and API contract.

The current Xcode deployment targets are **macOS 14.0** and **iOS 17.0**. Keep these minimums while adding newer OS capabilities behind availability checks; do not make the app require the latest OS just to use its latest AI option.

## Planned on-device AI and compatibility

The native AI migration is being developed on `feature/native-on-device-ai`.

- On iOS 26+ and macOS 26+, OPAL will prefer Apple Foundation Models only when the framework is available and the system model reports ready at runtime.
- On older supported OS versions, and whenever Apple's model is unavailable or unsuitable, OPAL will use an app-managed local model runtime.
- OPAL will manage model downloads, integrity checks, updates, storage, and removal. Users will not need to install Ollama, run Terminal commands, or supply an AI API key.
- If no local model can run on a device, retrieval and deterministic statistics should remain usable, with AI-dependent results clearly marked unavailable.
- OPAL will not silently send research text to a hosted AI provider.

The local-model choice is not fixed yet. It will be benchmarked for research extraction quality, Romanian and English support, speed, memory use, and storage on the actual Mac and iPhone target devices. The app may require several GB of storage for a higher-quality model.

These are architecture goals, not features already delivered in the current app. The iOS app still needs its own local research engine before it can operate independently.

## Research engine

Current discovery connectors:

- **OpenAlex:** scholarly works, reconstructed abstracts, authors, citations and open-access location metadata.
- **Crossref:** scholarly publication metadata and abstracts where deposited.
- **Eurostat:** official statistical dataset catalogue discovery. Catalogue matches are not treated as survey response data.
- **GDELT:** recent news article metadata and links. GDELT results are leads, not full-text reads.
- **Bluesky:** a bounded sample of public posts matching the query.

The engine keeps survey measurements, public discussion samples and scholarly research separate. It does not infer a population percentage from publication counts or public posts. A question-level public-opinion survey connector is not yet implemented.

Quick and Deep send different retrieval limits to the backend. Quick uses smaller samples; Deep searches up to 100 scholarly records per connector, 30 survey records and 40 public posts per discussion connector. These are bounded limits, not a promise that every result is relevant or that every page on the internet is searched.

## Build the macOS app

The build machine needs Xcode and Python 3.11 or newer. Open `OPAL.xcodeproj`, select the **OPAL** scheme and **My Mac**, and run or archive the app. On the first build, an Xcode build phase automatically creates a private packaging environment and installs the backend's build dependencies. It packages the engine into `OPAL.app/Contents/Resources/opal-engine`.

After packaging, people using the current Mac app do not need Python or Terminal to start the engine.

### Current AI configuration

The current Python engine supports Cloudflare Workers AI as its only AI provider. For abstract opinion extraction, public-post stance classification and AI synthesis, open **AI configuration** in the Mac app and enter an already-authorized Cloudflare Workers AI account ID, API token and model ID. The API token is stored in the macOS Keychain and passed only to the local engine process. It is not committed to the repository or included in report exports.

This is the existing implementation, not the intended final setup. The native local-AI migration will replace this as the required path. Without current AI configuration, OPAL retrieves source records and extractive summaries but leaves opinion classifications unavailable rather than guessing.

## Build the iOS app

In Xcode, select the **OPAL iOS** target and an iPhone or iPad simulator/device. The target currently supports iOS 17 and later.

The iOS UI is shared and adapts to compact screens. Its current research connection requires an HTTPS OPAL backend deployment. Set the iOS target's `OPAL_API_BASE_URL` build setting to that service's HTTPS base URL. This is a known limitation that the native research-engine phase must remove; the goal is for iPhone research to run on the iPhone itself.

## Current limitations

- iOS has a build target but no deployed HTTPS research service yet.
- Survey discovery is not the same as question-level survey measurements; a validated public-opinion survey connector remains to be implemented.
- News discovery currently returns metadata and links, not full article text.
- Scholarly opinion review currently uses retrieved abstracts, not complete paper text.
- The local Mac engine currently uses port 8000.
