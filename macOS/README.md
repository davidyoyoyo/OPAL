# OPAL for macOS

This directory contains the native macOS application. The existing Next.js website and Python API remain in the repository.

## Architecture

- **Native client:** SwiftUI.
- **Research engine:** the Python/FastAPI backend in `../backend`, packaged into the app as a private executable.
- **Communication:** local HTTP on `127.0.0.1:8000`; no public server is required.
- **Lifecycle:** OPAL starts its bundled engine when the app opens, waits for its health endpoint, and stops the process it started when the app quits. If a compatible OPAL engine is already listening, the app reuses it and does not terminate a process it did not start.

## Build the app in Xcode

The build machine needs Xcode and Python 3.11 or newer. PyInstaller is a build-time dependency only; people using the packaged OPAL app do not need to install Python or start a terminal process.

Open `macOS/OPAL.xcodeproj`, select the OPAL scheme and **My Mac**, and run or archive the app. On the first build, an Xcode build phase automatically creates a private packaging environment and installs the backend's build dependencies. It then packages the backend into `OPAL.app/Contents/Resources/opal-engine`. Later builds reuse that private environment.

This setup step is performed by Xcode; it does not ask the user to start the engine or run a separate Terminal command.

The app will show a clear error if that bundled executable is missing. It does not silently fall back to asking the user to start Python manually.

## Current limitations

- The app currently sends searches to the local `/research` endpoint.
- Quick and Deep still use the same search pipeline.
- The backend's source coverage and full-text retrieval are still being expanded.
- The local engine currently uses port 8000. If another unrelated service occupies that port, OPAL cannot start its own engine there yet.
