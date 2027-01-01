import Foundation

struct OPALModelProfile: Sendable {
    let displayName: String
    let parameterCount: String
    let quantization: String
    let approximateDownloadSize: String
    let license: String
    let languageNotes: String
    let artifact: OPALModelArtifact
}

/// Model catalogue uses immutable upstream revisions and publisher-visible
/// SHA-256 values. A model is not activated until OPALModelStore verifies it.
enum OPALModelCatalog {
    static let qwen3FourB = OPALModelProfile(
        displayName: "Qwen3 4B",
        parameterCount: "4 billion",
        quantization: "Q4_K_M",
        approximateDownloadSize: "2.5 GB",
        license: "Apache-2.0",
        languageNotes: "The model card reports support for 100+ languages; OPAL must still test Romanian extraction quality.",
        artifact: OPALModelArtifact(
            identifier: "qwen3-4b-q4-k-m-bc640142",
            filename: "Qwen3-4B-Q4_K_M.gguf",
            downloadURL: URL(string: "https://huggingface.co/Qwen/Qwen3-4B-GGUF/resolve/bc640142c66e1fdd12af0bd68f40445458f3869b/Qwen3-4B-Q4_K_M.gguf")!,
            expectedSHA256: "7485fe6f11af29433bc51cab58009521f205840f5b4ae3a32fa7f92e8534fdf5",
            expectedByteCount: nil,
            minimumFreeSpaceBytes: 3_000_000_000
        )
    )


    static let qwen3OnePointSevenB = OPALModelProfile(
        displayName: "Qwen3 1.7B",
        parameterCount: "1.7 billion",
        quantization: "Q4_K_M",
        approximateDownloadSize: "1.28 GB",
        license: "Apache-2.0",
        languageNotes: "Smaller device profile. Multilingual extraction quality must be benchmarked before release.",
        artifact: OPALModelArtifact(
            identifier: "qwen3-1.7b-q4-k-m-daeb8e2d",
            filename: "Qwen3-1.7B-Q4_K_M.gguf",
            downloadURL: URL(string: "https://huggingface.co/ggml-org/Qwen3-1.7B-GGUF/resolve/daeb8e2d528a760970442092f6bf1e55c3b659eb/Qwen3-1.7B-Q4_K_M.gguf")!,
            expectedSHA256: "d2387ca2dbfee2ffabce7120d3770dadca0b293052bc2f0e138fdc940d9bc7b5",
            expectedByteCount: nil,
            minimumFreeSpaceBytes: 2_000_000_000
        )
    )

    static let initialProfiles: [OPALModelProfile] = [
        qwen3FourB,
        qwen3OnePointSevenB
    ]
}
