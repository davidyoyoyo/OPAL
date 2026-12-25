# OPAL apps

OPAL shares one SwiftUI research interface between its macOS and iOS app targets. The existing Next.js website and Python API remain in the repository.

## Platform architecture

- **macOS:** the app bundles the Python/FastAPI engine as a private executable, launches it in the background, and stops the process it started when the app quits.
- **iOS:** the same interface connects to a configured OPAL HTTPS research service. iOS cannot launch the bundled Python server as a child process.
- **Shared:** question entry, research results, evidence records, source links, and Excel export use the same SwiftUI views and API contract.

## Build the macOS app

The build machine needs Xcode and Python 3.11 or newer. Open `OPAL.xcodeproj`, select the **OPAL** scheme and **My Mac**, and run or archive the app. On the first build, an Xcode build phase automatically creates a private packaging environment and installs the backend's build dependencies. It packages the engine into `OPAL.app/Contents/Resources/opal-engine`.

After packaging, people using the Mac app do not need Python or Terminal to start the engine.

## Build the iOS app

In Xcode, select the **OPAL iOS** target and an iPhone or iPad simulator/device. The target supports iOS 17 and later.

The iOS UI is now a shared-code target and is designed to adapt to compact screens. Its research connection is intentionally not pointed at a fake server: `OPAL_API_BASE_URL` must be set to the HTTPS address of a deployed OPAL backend before iOS research requests can run. The Mac app continues to use its bundled local engine.

For a development build, set the iOS target's `OPAL_API_BASE_URL` build setting to the backend's HTTPS base URL. The app checks that the configured URL uses HTTPS.

## Current limitations

- The iOS app target can be built and its shared interface can run, but it needs a deployed HTTPS backend before it can perform research.
- The backend's source coverage and full-text retrieval are still being expanded.
- Quick and Deep still use the same backend search pipeline.
- The macOS local engine currently uses port 8000.
