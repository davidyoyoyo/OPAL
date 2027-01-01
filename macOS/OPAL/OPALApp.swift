import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

@MainActor
final class OPALModelDownloadStatus: ObservableObject {
    static let shared = OPALModelDownloadStatus()
    @Published var progress: Double?

    private init() {}
}

/// Shared contract for local AI providers. The research engine will use this
/// boundary instead of depending directly on one model vendor or framework.
@MainActor
protocol OPALAIProvider {
    var identifier: String { get }
    func generate(systemPrompt: String, userPrompt: String) async throws -> String
}

enum OPALAIProviderError: LocalizedError {
    case appleModelUnavailable
    case unsupportedLanguage(String)
    case emptyResponse

    var errorDescription: String? {
        switch self {
        case .appleModelUnavailable:
            return "Apple's on-device model is not ready on this device. OPAL must use its managed local-model fallback."
        case .unsupportedLanguage(let language):
            return "Apple's on-device model does not report support for \(language). OPAL must use its multilingual local-model fallback."
        case .emptyResponse:
            return "The local AI model returned an empty response."
        }
    }
}

/// Runtime capability includes language support; an OS version or device
/// model alone is not enough to decide whether this provider can be used.
enum OPALAIAvailability: Equatable {
    case appleFoundationModelsReady(contextSize: Int)
    case appleModelDoesNotSupportRequestedLanguage
    case managedLocalModelRequired

    static func current(for locale: Locale) -> OPALAIAvailability {
#if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            let model = SystemLanguageModel.default
            guard model.isAvailable else { return .managedLocalModelRequired }
            guard model.supportsLocale(locale) else {
                return .appleModelDoesNotSupportRequestedLanguage
            }
            return .appleFoundationModelsReady(contextSize: model.contextSize)
        }
#endif
        return .managedLocalModelRequired
    }
}

@MainActor
enum OPALAIProviderFactory {
    /// Returns Apple's on-device provider only when the framework exists,
    /// the model is ready, and it supports the requested language.
    static func makeAppleProviderIfAvailable(for locale: Locale) -> (any OPALAIProvider)? {
#if canImport(FoundationModels)
        if #available(iOS 26.0, macOS 26.0, *) {
            let model = SystemLanguageModel.default
            guard model.isAvailable, model.supportsLocale(locale) else { return nil }
            return AppleFoundationModelsProvider()
        }
#endif
        return nil
    }

    /// Prefer Apple's built-in on-device model when ready for the requested
    /// language; otherwise use OPAL's managed GGUF model.
    static func makePreferredProvider(for locale: Locale) -> any OPALAIProvider {
        if let appleProvider = makeAppleProviderIfAvailable(for: locale) {
            return appleProvider
        }
        return OPALLlamaProvider()
    }
}

#if canImport(FoundationModels)
@available(iOS 26.0, macOS 26.0, *)
@MainActor
private struct AppleFoundationModelsProvider: OPALAIProvider {
    let identifier = "apple-foundation-models"

    func generate(systemPrompt: String, userPrompt: String) async throws -> String {
        let model = SystemLanguageModel.default
        guard model.isAvailable else { throw OPALAIProviderError.appleModelUnavailable }

        // A new session per request keeps independent research tasks isolated.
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
