# OPAL for macOS

This directory contains the native macOS application. The existing Next.js website and Python API remain in the repository unchanged.

## Architecture

- **Native client:** SwiftUI, opened and built with Xcode.
- **Research engine:** the existing Python/FastAPI backend in `../backend`.
- **Communication:** local HTTP on loopback only; the app will talk to the engine on this Mac.
- **Local data:** a small local database/cache with explicit size limits. The Common Crawl archive and other large indexes remain remote.

## Open in Xcode

Open `OPAL.xcodeproj` in Xcode, select the OPAL scheme, choose **My Mac**, and run.

## Current implementation stage

The first milestone is the native application shell and its research workflow UI. Search execution, engine lifecycle management, persistence, and packaging will be integrated in subsequent steps. The UI must not display fabricated search results or imply that a search ran before the engine is connected.
