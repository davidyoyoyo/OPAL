import Foundation

@MainActor
final class OPALLlamaProvider: OPALAIProvider {
    let identifier = "llama.cpp"
    private let profile: OPALModelProfile
    // A provider instance is reused across review batches. Cache the verified
    // model URL so each generation does not re-hash a multi-gigabyte GGUF file.
    private var verifiedModelURL: URL?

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
        do {
            let modelURL: URL
            if let verifiedModelURL {
                modelURL = verifiedModelURL
            } else {
                modelURL = try await OPALModelStore.shared.install(profile.artifact) { progress in
                    Task { @MainActor in
                        OPALModelDownloadStatus.shared.progress = progress
                    }
                }
                verifiedModelURL = modelURL
            }
            OPALModelDownloadStatus.shared.progress = nil
            try await OPALLlamaRuntime.shared.loadModel(at: modelURL)
            return try await OPALLlamaRuntime.shared.generate(
                systemPrompt: systemPrompt,
                userPrompt: userPrompt
            )
        } catch {
            OPALModelDownloadStatus.shared.progress = nil
            throw error
        }
    }

    func unloadModel() async {
        await OPALLlamaRuntime.shared.unload()
    }
}
