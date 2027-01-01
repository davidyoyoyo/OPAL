import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Shared contract for local AI providers. The research engine will use this
/// boundary instead of depending directly on one model vendor or framework.
@MainActor
protocol OPALAIProvider {
    var identifier: String { get }
    func generate(systemPrompt: String, userPrompt: String) async throws -> String
}

enum OPALAIProviderError: LocalizedError {
    case appleModelUnavailable
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .appleModelUnavailable:
            return "Apple's on-device model is not ready on this device. OPAL must use its managed local-model fallback."
        case .emptyResponse:
            return "The local AI model returned an empty response."
        }
    }
}

/// Reports runtime capability, not just the OS version. A supported OS does
/// not guarantee that Apple's model is eligible, downloaded, or ready.
enum OPALAIAvailability: Equatable {
    case appleFoundationModelsReady
    case managedLocalModelRequired

    static var current: OPALAIAvailability {
#if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            return SystemLanguageModel.default.isAvailable
                ? .appleFoundationModelsReady
                : .managedLocalModelRequired
        }
#endif
        return .managedLocalModelRequired
    }
}

@MainActor
enum OPALAIProviderFactory {
    /// Returns Apple's on-device provider only when the framework exists and
    /// the OS reports that its on-device model is currently ready.
    static func makeAppleProviderIfAvailable() -> (any OPALAIProvider)? {
#if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *),
           SystemLanguageModel.default.isAvailable {
            return AppleFoundationModelsProvider()
        }
#endif
        return nil
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, *)
@MainActor
private struct AppleFoundationModelsProvider: OPALAIProvider {
    let identifier = "apple-foundation-models"

    func generate(systemPrompt: String, userPrompt: String) async throws -> String {
        // Use a fresh session per request. This avoids concurrent calls against
        // a single LanguageModelSession and keeps each request self-contained.
        let session = LanguageModelSession(instructions: systemPrompt)
        let response = try await session.respond(to: userPrompt)
        let content = response.content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !content.isEmpty else { throw OPALAIProviderError.emptyResponse }
        return content
    }
}
#endif

#if os(macOS)
import AppKit

@MainActor
final class OPALAppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        EngineRuntime.shared.stop()
    }
}

@main
struct OPALApp: App {
    @NSApplicationDelegateAdaptor(OPALAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup {
            ContentView().frame(minWidth: 900, minHeight: 620)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1120, height: 760)
    }
}
#elseif os(iOS)
@main
struct OPALApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
    }
}
#endif
