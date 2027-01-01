import Foundation

@MainActor
final class OPALLlamaProvider: OPALAIProvider {
    let identifier = "llama.cpp"
    private let profile: OPALModelProfile

    init(profile: OPALModelProfile? = nil) {
        #if os(iOS)
        self.profile = profile ?? OPALModelCatalog.qwen3OnePointSevenB
        #else
        self.profile = profile ?? OPALModelCatalog.qwen3FourB
        #endif
    }

    /// The first call downloads the pinned model into OPAL's Application
    /// Support directory, verifies its SHA-256, and only then loads it.
    func generate(systemPrompt: String, userPrompt: String) async throws -> String {
        let modelURL = try await OPALModelStore.shared.install(profile.artifact)
        try await OPALLlamaRuntime.shared.loadModel(at: modelURL)
        return try await OPALLlamaRuntime.shared.generate(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt
        )
    }

    func unloadModel() async {
        await OPALLlamaRuntime.shared.unload()
    }
}
