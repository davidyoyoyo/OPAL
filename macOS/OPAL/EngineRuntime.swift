import Foundation

import AppKit

@MainActor
final class EngineRuntime {
    static let shared = EngineRuntime()

    private var process: Process?
    private(set) var startedByThisApp = false

    private init() {}

    func ensureRunning() async throws {
        try await OPALNativeAIHTTPServer.shared.start()
        guard let nativeAIBaseURL = OPALNativeAIHTTPServer.shared.baseURL else {
            throw EngineRuntimeError.nativeAIUnavailable
        }
        if (try? await EngineAPI.checkHealth()) == true { return }

        if let process, process.isRunning {
            try await waitUntilReady()
            return
        }

        guard let resourceURL = Bundle.main.resourceURL else {
            throw EngineRuntimeError.missingBundle
        }

        let executableURL = resourceURL
            .appendingPathComponent("opal-engine", isDirectory: true)
            .appendingPathComponent("opal-engine")

        guard FileManager.default.isExecutableFile(atPath: executableURL.path) else {
            throw EngineRuntimeError.missingEngine
        }

        let child = Process()
        var childEnvironment = ProcessInfo.processInfo.environment
        // AI inference stays inside the app process. The Python research engine
        // calls this loopback-only bridge; no hosted provider or API key is used.
        childEnvironment["OPAL_AI_PROVIDER"] = "native_local"
        childEnvironment["OPAL_LOCAL_AI_BASE_URL"] = nativeAIBaseURL
        childEnvironment.removeValue(forKey: "CLOUDFLARE_ACCOUNT_ID")
        childEnvironment.removeValue(forKey: "CLOUDFLARE_API_TOKEN")
        childEnvironment.removeValue(forKey: "OPAL_AI_MODEL")
        child.environment = childEnvironment
        child.executableURL = executableURL
        child.currentDirectoryURL = executableURL.deletingLastPathComponent()
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        try child.run()
        process = child
        startedByThisApp = true

        do {
            try await waitUntilReady()
        } catch {
            if child.isRunning { child.terminate() }
            process = nil
            startedByThisApp = false
            throw error
        }
    }

    func restartWithCurrentSettings() async throws {
        if startedByThisApp {
            stop()
        } else if (try? await EngineAPI.checkHealth()) == true {
            throw EngineRuntimeError.externalEngineAlreadyRunning
        }
        try await ensureRunning()
    }

    func stop() {
        OPALNativeAIHTTPServer.shared.stop()
        guard startedByThisApp, let process else { return }
        if process.isRunning {
            process.terminate()
            process.waitUntilExit()
        }
        self.process = nil
        startedByThisApp = false
    }

    private func waitUntilReady() async throws {
        for _ in 0..<60 {
            if (try? await EngineAPI.checkHealth()) == true { return }
            if let process, !process.isRunning { throw EngineRuntimeError.exited }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw EngineRuntimeError.startupTimeout
    }
}

private enum EngineRuntimeError: LocalizedError {
    case missingBundle
    case missingEngine
    case exited
    case startupTimeout
    case externalEngineAlreadyRunning
    case nativeAIUnavailable

    var errorDescription: String? {
        switch self {
        case .missingBundle:
            "OPAL could not locate its application resources."
        case .missingEngine:
            "The bundled research engine is missing. Rebuild OPAL from Xcode."
        case .exited:
            "The OPAL research engine stopped before it became ready."
        case .startupTimeout:
            "The OPAL research engine did not become ready within 30 seconds."
        case .externalEngineAlreadyRunning:
            "Another OPAL engine is already running. Close that instance and try again so OPAL can apply its saved AI settings."
        case .nativeAIUnavailable:
            "OPAL could not start its private on-device AI service."
        }
    }
}
