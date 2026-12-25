# OPAL apps

OPAL shares one SwiftUI research interface between its macOS and iOS app targets. The existing Next.js website and Python API remain in the repository.

## Platform architecture

- **macOS:** the app bundles the Python/FastAPI engine as a private executable, launches it in the background, and stops the process it started when the app quits.
- **iOS:** the same interface connects to a configured OPAL HTTPS research service. iOS cannot launch the bundled Python server as a child process.
- **Shared:** question entry, research results, evidence records, source links, and Excel exports use the same SwiftUI views and API contract.

## Research engine

Current discovery connectors:

- **OpenAlex:** scholarly works, reconstructed abstracts, authors, citations and open-access location metadata.
- **Crossref:** scholarly publication metadata and abstracts where deposited.
- **Eurostat:** official statistical dataset catalogue discovery. Catalogue matches are not treated as survey response data.
- **GDELT:** recent news article metadata and links. GDELT results are leads, not full-text reads.
- **Bluesky:** a bounded sample of public posts matching the query.

The engine keeps survey measurements, public discussion samples and scholarly research separate. It does not infer a population percentage from publication counts or public posts. A question-level public-opinion survey connector is not yet implemented.

Quick and Deep now send different retrieval limits to the backend. Quick uses smaller samples; Deep searches up to 100 scholarly records per connector, 30 survey records and 40 public posts per discussion connector. These are bounded limits, not a promise that every result is relevant or that every page on the internet is searched.

## Build the macOS app

The build machine needs Xcode and Python 3.11 or newer. Open `OPAL.xcodeproj`, select the **OPAL** scheme and **My Mac**, and run or archive the app. On the first build, an Xcode build phase automatically creates a private packaging environment and installs the backend's build dependencies. It packages the engine into `OPAL.app/Contents/Resources/opal-engine`.

After packaging, people using the Mac app do not need Python or Terminal to start the engine.

### Optional AI interpretation

The engine can retrieve source records without AI. For abstract opinion extraction, public-post stance classification and AI synthesis, open **AI configuration** in the Mac app and enter an already-authorized Cloudflare Workers AI account ID, API token and model ID. The API token is stored in the macOS Keychain and passed only to the local engine process. It is not committed to the repository or included in report exports.

Without AI configuration, OPAL shows raw source records and extractive summaries, and explicitly leaves opinion classifications unavailable rather than guessing.

## Build the iOS app

In Xcode, select the **OPAL iOS** target and an iPhone or iPad simulator/device. The target supports iOS 17 and later.

The iOS UI is shared and adapts to compact screens. Its research connection requires an HTTPS OPAL backend deployment. Set the iOS target's `OPAL_API_BASE_URL` build setting to that service's HTTPS base URL. The Mac app continues to use its bundled local engine.

## Current limitations

- iOS has a build target but no deployed HTTPS research service yet.
- Survey discovery is not the same as question-level survey measurements; a validated public-opinion survey connector remains to be implemented.
- News discovery currently returns metadata and links, not full article text.
- Scholarly opinion review currently uses retrieved abstracts, not complete paper text.
- The local Mac engine currently uses port 8000.
