#if os(macOS)
import Foundation
import Network
import NaturalLanguage

private final class OPALContinuationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var hasResumed = false

    func claimResume() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !hasResumed else { return false }
        hasResumed = true
        return true
    }
}

@MainActor
final class OPALNativeAIHTTPServer {
    static let shared = OPALNativeAIHTTPServer()

    private(set) var listeningPort: NWEndpoint.Port?

    var baseURL: String? {
        guard let listeningPort else { return nil }
        return "http://127.0.0.1:\(listeningPort.rawValue)"
    }
    private let queue = DispatchQueue(label: "com.davidyoyoyo.opal.native-ai-http")
    private var listener: NWListener?
    private var provider: (any OPALAIProvider)?

    private init() {}

    func start() async throws {
        if listener != nil { return }

        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(
            host: .ipv4(.loopback),
            port: .any
        )

        let newListener = try NWListener(using: parameters)
        newListener.newConnectionHandler = { [weak self] connection in
            Task { @MainActor in
                self?.accept(connection)
            }
        }

        let boundPort: NWEndpoint.Port = try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<NWEndpoint.Port, Error>) in
            let resumeGate = OPALContinuationGate()
            newListener.stateUpdateHandler = { state in
                let result: Result<NWEndpoint.Port, Error>?
                switch state {
                case .ready:
                    if let port = newListener.port {
                        result = .success(port)
                    } else {
                        result = .failure(URLError(.cannotFindHost))
                    }
                case .failed(let error):
                    result = .failure(error)
                case .cancelled:
                    result = .failure(URLError(.cancelled))
                default:
                    result = nil
                }

                guard let result, resumeGate.claimResume() else { return }
                switch result {
                case .success(let port):
                    continuation.resume(returning: port)
                case .failure(let error):
                    continuation.resume(throwing: error)
                }
            }
            newListener.start(queue: queue)
        }

        listener = newListener
        listeningPort = boundPort
    }

    func stop() {
        listener?.cancel()
        listener = nil
        listeningPort = nil
        provider = nil
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receiveRequest(connection, accumulated: Data())
    }

    private func receiveRequest(_ connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) {
            [weak self] data, _, isComplete, error in
            Task { @MainActor in
                guard let self else { return }
                var combined = accumulated
                if let data { combined.append(data) }

                if let error {
                    self.sendError(connection, status: 400, message: error.localizedDescription)
                    return
                }

                do {
                    if let request = try Self.parseRequest(combined) {
                        await self.process(request, on: connection)
                        return
                    }
                    if isComplete {
                        self.sendError(connection, status: 400, message: "Incomplete HTTP request.")
                        return
                    }
                    if combined.count > 1_100_000 {
                        self.sendError(connection, status: 413, message: "Request body is too large.")
                        return
                    }
                    self.receiveRequest(connection, accumulated: combined)
                } catch {
                    self.sendError(connection, status: 400, message: error.localizedDescription)
                }
            }
        }
    }

    private static func parseRequest(_ data: Data) throws -> (path: String, body: Data)? {
        let separator = Data([13, 10, 13, 10])
        guard let range = data.range(of: separator) else { return nil }

        let headerData = data[..<range.lowerBound]
        guard let header = String(data: headerData, encoding: .utf8) else {
            throw URLError(.cannotDecodeContentData)
        }
        let lines = header.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { throw URLError(.badServerResponse) }
        let parts = requestLine.split(separator: " ")
        guard parts.count == 3, parts[0] == "POST" else {
            throw URLError(.unsupportedURL)
        }

        var contentLength = 0
        for line in lines.dropFirst() {
            let pair = line.split(separator: ":", maxSplits: 1)
            if pair.count == 2, pair[0].trimmingCharacters(in: .whitespaces).lowercased() == "content-length" {
                contentLength = Int(pair[1].trimmingCharacters(in: .whitespaces)) ?? 0
                break
            }
        }
        guard contentLength > 0, contentLength <= 1_000_000 else {
            throw URLError(.dataLengthExceedsMaximum)
        }

        let bodyStart = range.upperBound
        guard data.count >= bodyStart + contentLength else { return nil }
        return (String(parts[1]), data.subdata(in: bodyStart..<(bodyStart + contentLength)))
    }

    private func process(_ request: (path: String, body: Data), on connection: NWConnection) async {
        guard request.path == "/v1/chat/completions" else {
            sendError(connection, status: 404, message: "Unknown endpoint.")
            return
        }

        do {
            guard
                let object = try JSONSerialization.jsonObject(with: request.body) as? [String: Any],
                let messages = object["messages"] as? [[String: Any]],
                messages.count >= 2,
                let systemPrompt = messages.first(where: { ($0["role"] as? String) == "system" })?["content"] as? String,
                let userPrompt = messages.first(where: { ($0["role"] as? String) == "user" })?["content"] as? String
            else {
                sendError(connection, status: 422, message: "Expected system and user messages.")
                return
            }

            if provider == nil {
                let recognizer = NLLanguageRecognizer()
                recognizer.processString(String(userPrompt.suffix(6_000)))
                let requestedLocale = recognizer.dominantLanguage.map { Locale(identifier: $0.rawValue) } ?? Locale.current
                provider = OPALAIProviderFactory.makePreferredProvider(for: requestedLocale)
            }
            guard let provider else {
                sendError(connection, status: 503, message: "No local AI provider is available.")
                return
            }

            let generatedContent: String
            do {
                generatedContent = try await provider.generate(
                    systemPrompt: systemPrompt,
                    userPrompt: userPrompt
                )
            } catch {
                guard provider.identifier == "apple-foundation-models" else { throw error }
                // If Apple's system model becomes unavailable mid-session,
                // switch to OPAL's managed local model. Never use a cloud path.
                let fallback = OPALLlamaProvider()
                self.provider = fallback
                generatedContent = try await fallback.generate(
                    systemPrompt: systemPrompt,
                    userPrompt: userPrompt
                )
            }
            let response: [String: Any] = [
                "id": "opal-local-completion",
                "object": "chat.completion",
                "choices": [[
                    "index": 0,
                    "message": ["role": "assistant", "content": generatedContent],
                    "finish_reason": "stop"
                ]]
            ]
            let responseData = try JSONSerialization.data(withJSONObject: response)
            send(connection, status: 200, body: responseData)
        } catch {
            sendError(connection, status: 500, message: error.localizedDescription)
        }
    }

    private func sendError(_ connection: NWConnection, status: Int, message: String) {
        let body = (try? JSONSerialization.data(withJSONObject: ["error": ["message": message]])) ?? Data()
        send(connection, status: status, body: body)
    }

    private func send(_ connection: NWConnection, status: Int, body: Data) {
        let reason = status == 200 ? "OK" : (status == 404 ? "Not Found" : (status == 413 ? "Payload Too Large" : "Error"))
        var response = Data("HTTP/1.1 \(status) \(reason)\r\n".utf8)
        response.append(Data("Content-Type: application/json\r\n".utf8))
        response.append(Data("Content-Length: \(body.count)\r\n".utf8))
        response.append(Data("Connection: close\r\n\r\n".utf8))
        response.append(body)
        connection.send(content: response, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }
}
#endif
