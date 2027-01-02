import Foundation
import LlamaSwift

enum OPALLlamaRuntimeError: LocalizedError {
    case modelNotLoaded
    case modelLoadFailed
    case contextCreationFailed
    case promptTooLong
    case tokenizationFailed
    case decodeFailed
    case samplerCreationFailed

    var errorDescription: String? {
        switch self {
        case .modelNotLoaded: return "The local language model has not been loaded."
        case .modelLoadFailed: return "OPAL could not load the downloaded GGUF model."
        case .contextCreationFailed: return "OPAL could not allocate a context for the local model."
        case .promptTooLong: return "The research passage is too long for the active local model context."
        case .tokenizationFailed: return "OPAL could not tokenize the local AI prompt."
        case .decodeFailed: return "The local model could not process the prompt."
        case .samplerCreationFailed: return "OPAL could not initialize text generation."
        }
    }
}

/// Native llama.cpp inference for verified GGUF files.
///
/// This actor serializes access to llama.cpp's model/context and owns their
/// lifetimes. It deliberately exposes plain text generation only; structured
/// outputs are decoded and validated by OPAL's typed provider layer.
actor OPALLlamaRuntime {
    static let shared = OPALLlamaRuntime()

    private var model: OpaquePointer?
    private var context: OpaquePointer?
    private var modelURL: URL?
    private var backendInitialized = false
    private var contextTokenLimit = 4096

    private init() {}

    var isLoaded: Bool { model != nil && context != nil }

    func loadModel(at url: URL, contextTokens: UInt32 = 4096) throws {
        if modelURL == url, isLoaded { return }
        unload()

        if !backendInitialized {
            llama_backend_init()
            backendInitialized = true
        }

        var modelParameters = llama_model_default_params()
        modelParameters.n_gpu_layers = 99

        let loadedModel = url.path.withCString {
            llama_model_load_from_file($0, modelParameters)
        }
        guard let loadedModel else {
            throw OPALLlamaRuntimeError.modelLoadFailed
        }

        var contextParameters = llama_context_default_params()
        contextParameters.n_ctx = contextTokens
        contextParameters.n_batch = min(contextTokens, 512)

        guard let loadedContext = llama_init_from_model(loadedModel, contextParameters) else {
            llama_model_free(loadedModel)
            throw OPALLlamaRuntimeError.contextCreationFailed
        }

        model = loadedModel
        context = loadedContext
        contextTokenLimit = Int(contextTokens)
        modelURL = url
    }

    func unload() {
        if let context {
            llama_free(context)
            self.context = nil
        }
        if let model {
            llama_model_free(model)
            self.model = nil
        }
        modelURL = nil
        contextTokenLimit = 4096
    }

    func generate(
        systemPrompt: String,
        userPrompt: String,
        maximumOutputTokens: Int32 = 1200
    ) throws -> String {
        guard let model, let context else {
            throw OPALLlamaRuntimeError.modelNotLoaded
        }

        // Every call is a separate extraction task, not a continuation of the
        // previous source batch. Clear the KV cache before reusing position 0;
        // otherwise old batch tokens remain in the context and contaminate or
        // break subsequent generations.
        llama_memory_clear(llama_get_memory(context), true)

        // Qwen3 chat format. /no_think keeps extraction responses concise and
        // avoids spending the output budget on a reasoning trace.
        let prompt = """
        <|im_start|>system
        \(systemPrompt)
        /no_think
        <|im_end|>
        <|im_start|>user
        \(userPrompt)
        <|im_end|>
        <|im_start|>assistant
        """

        let vocabulary = llama_model_get_vocab(model)
        let utf8Length = Int32(prompt.utf8.count)
        var tokens = [llama_token](repeating: 0, count: max(Int(utf8Length) + 2, 8))
        var tokenCount: Int32 = 0

        for _ in 0..<3 {
            tokenCount = prompt.withCString {
                llama_tokenize(
                    vocabulary,
                    $0,
                    utf8Length,
                    &tokens,
                    Int32(tokens.count),
                    true,
                    true
                )
            }
            if tokenCount >= 0 { break }
            guard tokenCount != Int32.min else {
                throw OPALLlamaRuntimeError.tokenizationFailed
            }
            tokens = [llama_token](repeating: 0, count: Int(-tokenCount))
        }

        guard tokenCount > 0 else {
            throw OPALLlamaRuntimeError.tokenizationFailed
        }

        let promptTokens = Array(tokens.prefix(Int(tokenCount)))
        let availableOutputTokens = contextTokenLimit - promptTokens.count - 1
        guard availableOutputTokens >= 64 else {
            throw OPALLlamaRuntimeError.promptTooLong
        }
        // llama.cpp's context includes both prompt and generated tokens.
        // Never let a nominal 1,200-token output budget overrun a nearly-full
        // 4,096-token context and turn a valid review into a decode failure.
        let outputTokenLimit = min(Int(maximumOutputTokens), availableOutputTokens)

        var batch = llama_batch_init(Int32(promptTokens.count + 1), 0, 1)
        defer { llama_batch_free(batch) }

        batch.n_tokens = Int32(promptTokens.count)
        for index in promptTokens.indices {
            batch.token[index] = promptTokens[index]
            batch.pos[index] = Int32(index)
            batch.n_seq_id[index] = 1
            if let sequenceIDs = batch.seq_id, let sequenceID = sequenceIDs[index] {
                sequenceID[0] = 0
            }
            batch.logits[index] = 0
        }
        batch.logits[Int(batch.n_tokens) - 1] = 1

        guard llama_decode(context, batch) == 0 else {
            throw OPALLlamaRuntimeError.decodeFailed
        }

        var samplerParameters = llama_sampler_chain_default_params()
        samplerParameters.no_perf = true
        guard let sampler = llama_sampler_chain_init(samplerParameters) else {
            throw OPALLlamaRuntimeError.samplerCreationFailed
        }
        defer { llama_sampler_free(sampler) }

        llama_sampler_chain_add(sampler, llama_sampler_init_top_k(20))
        llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.8, 1))
        llama_sampler_chain_add(sampler, llama_sampler_init_temp(0.1))
        llama_sampler_chain_add(sampler, llama_sampler_init_dist(42))

        var generatedBytes: [UInt8] = []
        var currentPosition = batch.n_tokens

        for _ in 0..<outputTokenLimit {
            let nextToken = llama_sampler_sample(sampler, context, -1)
            if llama_vocab_is_eog(vocabulary, nextToken) { break }
            llama_sampler_accept(sampler, nextToken)

            var buffer = [CChar](repeating: 0, count: 128)
            var pieceLength = llama_token_to_piece(
                vocabulary,
                nextToken,
                &buffer,
                Int32(buffer.count),
                0,
                false
            )
            if pieceLength < 0 {
                buffer = [CChar](repeating: 0, count: Int(-pieceLength))
                pieceLength = llama_token_to_piece(
                    vocabulary,
                    nextToken,
                    &buffer,
                    Int32(buffer.count),
                    0,
                    false
                )
            }
            if pieceLength > 0 {
                generatedBytes += buffer.prefix(Int(pieceLength)).map {
                    UInt8(bitPattern: $0)
                }
            }

            guard Int(currentPosition) < contextTokenLimit else { break }
            batch.n_tokens = 1
            batch.token[0] = nextToken
            batch.pos[0] = currentPosition
            batch.n_seq_id[0] = 1
            if let sequenceIDs = batch.seq_id, let sequenceID = sequenceIDs[0] {
                sequenceID[0] = 0
            }
            batch.logits[0] = 1
            currentPosition += 1

            guard llama_decode(context, batch) == 0 else {
                throw OPALLlamaRuntimeError.decodeFailed
            }
        }

        let result = String(decoding: generatedBytes, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { throw OPALAIProviderError.emptyResponse }
        return result
    }
}
