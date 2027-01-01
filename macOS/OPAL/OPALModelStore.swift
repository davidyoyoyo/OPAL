import CryptoKit
import Foundation

/// Immutable metadata for one downloadable model artifact.
///
/// The catalogue that supplies this descriptor must pin an immutable model
/// revision and publish the expected SHA-256 and exact byte count.
struct OPALModelArtifact: Sendable {
    let identifier: String
    let filename: String
    let downloadURL: URL
    let expectedSHA256: String
    let expectedByteCount: Int64?
    let minimumFreeSpaceBytes: Int64

    var isValid: Bool {
        !identifier.isEmpty
            && !filename.isEmpty
            && !filename.contains("/")
            && !filename.contains("..")
            && downloadURL.scheme?.lowercased() == "https"
            && expectedSHA256.count == 64
            && expectedSHA256.allSatisfy(\.isHexDigit)
            && (expectedByteCount.map { $0 > 0 } ?? true)
    }
}

private final class OPALModelDownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let onProgress: @Sendable (Double) -> Void

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let fraction = min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0), 1)
        onProgress(fraction)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        // The async URLSession API owns the temporary file and returns its URL.
    }
}

enum OPALModelStoreError: LocalizedError {
    case invalidArtifact
    case missingApplicationSupport
    case insufficientStorage(required: Int64, available: Int64)
    case unexpectedFileSize(expected: Int64, actual: Int64)
    case checksumMismatch
    case destinationAlreadyExists

    var errorDescription: String? {
        switch self {
        case .invalidArtifact:
            return "OPAL rejected invalid model download metadata."
        case .missingApplicationSupport:
            return "OPAL could not locate its private model storage directory."
        case .insufficientStorage(let required, let available):
            return "OPAL needs at least \(required / 1_000_000_000) GB free to install this model, but only \(available / 1_000_000_000) GB is available."
        case .unexpectedFileSize(let expected, let actual):
            return "The model download was incomplete (expected \(expected) bytes, received \(actual))."
        case .checksumMismatch:
            return "The downloaded model failed its integrity check and was not installed."
        case .destinationAlreadyExists:
            return "A model with this identifier is already installed."
        }
    }
}

/// App-owned model storage. Downloads are staged, size-checked and SHA-256
/// verified before they become visible as installed model files.
actor OPALModelStore {
    static let shared = OPALModelStore()

    private let fileManager = FileManager.default

    private init() {}

    func installedModelURL(for artifact: OPALModelArtifact) throws -> URL? {
        guard artifact.isValid else { throw OPALModelStoreError.invalidArtifact }
        let destination = try modelDirectory()
            .appendingPathComponent(artifact.identifier, isDirectory: true)
            .appendingPathComponent(artifact.filename, isDirectory: false)

        guard fileManager.fileExists(atPath: destination.path) else { return nil }
        if let expectedByteCount = artifact.expectedByteCount,
           try fileSize(at: destination) != expectedByteCount {
            return nil
        }
        guard try sha256(of: destination) == artifact.expectedSHA256.lowercased() else {
            return nil
        }
        return destination
    }

    /// Downloads a model into Application Support. The returned URL is only
    /// provided after the complete file passes both size and checksum checks.
    func install(
        _ artifact: OPALModelArtifact,
        onProgress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> URL {
        guard artifact.isValid else { throw OPALModelStoreError.invalidArtifact }

        if let existing = try installedModelURL(for: artifact) {
            return existing
        }

        let supportDirectory = try modelDirectory()
        let attributes = try fileManager.attributesOfFileSystem(forPath: supportDirectory.path)
        let availableSpace = (attributes[.systemFreeSize] as? NSNumber)?.int64Value ?? 0
        guard availableSpace >= artifact.minimumFreeSpaceBytes else {
            throw OPALModelStoreError.insufficientStorage(
                required: artifact.minimumFreeSpaceBytes,
                available: availableSpace
            )
        }

        let directory = supportDirectory
            .appendingPathComponent(artifact.identifier, isDirectory: true)
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )

        let destination = directory.appendingPathComponent(artifact.filename)
        let staging = directory.appendingPathComponent(
            ".\(artifact.filename).\(UUID().uuidString).download"
        )

        defer {
            try? fileManager.removeItem(at: staging)
        }

        // Retry transient network failures automatically. Each attempt uses a
        // fresh temporary download; an interrupted partial file is never treated
        // as a model and the user can safely retry by running research again.
        let (temporaryURL, response) = try await downloadWithRetry(
            from: artifact.downloadURL,
            onProgress: onProgress
        )
        guard let http = response as? HTTPURLResponse,
              (200..<300).contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }

        try fileManager.moveItem(at: temporaryURL, to: staging)

        let actualSize = try fileSize(at: staging)
        if let expectedByteCount = artifact.expectedByteCount,
           actualSize != expectedByteCount {
            throw OPALModelStoreError.unexpectedFileSize(
                expected: expectedByteCount,
                actual: actualSize
            )
        }

        let actualHash = try sha256(of: staging)
        guard actualHash == artifact.expectedSHA256.lowercased() else {
            throw OPALModelStoreError.checksumMismatch
        }

        // Replace an invalid/incomplete prior copy only after the new artifact
        // has passed verification.
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.removeItem(at: destination)
        }
        try fileManager.moveItem(at: staging, to: destination)
        return destination
    }

    private func downloadWithRetry(
        from url: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws -> (URL, URLResponse) {
        let maximumAttempts = 3

        for attempt in 1...maximumAttempts {
            try Task.checkCancellation()
            let delegate = OPALModelDownloadProgressDelegate { fraction in
                onProgress(fraction)
            }

            do {
                let (temporaryURL, response) = try await URLSession.shared.download(
                    from: url,
                    delegate: delegate
                )

                guard let http = response as? HTTPURLResponse else {
                    throw URLError(.badServerResponse)
                }

                if (200..<300).contains(http.statusCode) {
                    return (temporaryURL, response)
                }

                // Retry only responses that commonly indicate a temporary
                // service or rate-limit problem. Other HTTP errors are final.
                guard http.statusCode == 408
                    || http.statusCode == 429
                    || (500..<600).contains(http.statusCode) else {
                    throw URLError(.badServerResponse)
                }

                guard attempt < maximumAttempts else {
                    throw URLError(.badServerResponse)
                }
            } catch {
                if Task.isCancelled || (error as? URLError)?.code == .cancelled {
                    throw CancellationError()
                }

                let retryableCodes: Set<URLError.Code> = [
                    .timedOut,
                    .networkConnectionLost,
                    .notConnectedToInternet,
                    .cannotConnectToHost,
                    .dnsLookupFailed,
                    .resourceUnavailable
                ]
                let isRetryable = (error as? URLError).map {
                    retryableCodes.contains($0.code)
                } ?? false

                guard isRetryable, attempt < maximumAttempts else {
                    throw error
                }
            }

            onProgress(0)
            try await Task.sleep(for: .seconds(pow(2.0, Double(attempt))))
        }

        throw URLError(.networkConnectionLost)
    }

    func removeInstalledModel(identifier: String) throws {
        guard !identifier.isEmpty,
              !identifier.contains("/"),
              !identifier.contains("..") else {
            throw OPALModelStoreError.invalidArtifact
        }

        let directory = try modelDirectory()
            .appendingPathComponent(identifier, isDirectory: true)
        guard fileManager.fileExists(atPath: directory.path) else { return }
        try fileManager.removeItem(at: directory)
    }

    private func modelDirectory() throws -> URL {
        guard let support = fileManager.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else {
            throw OPALModelStoreError.missingApplicationSupport
        }

        let directory = support
            .appendingPathComponent("OPAL", isDirectory: true)
            .appendingPathComponent("Models", isDirectory: true)
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        return directory
    }

    private func fileSize(at url: URL) throws -> Int64 {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        return Int64(values.fileSize ?? -1)
    }

    private func sha256(of url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var hasher = SHA256()
        while true {
            let chunk = try handle.read(upToCount: 1_048_576) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }

        return hasher.finalize()
            .map { String(format: "%02x", $0) }
            .joined()
    }
}
