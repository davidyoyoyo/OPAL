import Foundation
import Security
import SwiftUI

struct CloudflareAISettings: Codable {
    var accountID: String
    var apiToken: String
    var model: String

    static let defaultModel = "@cf/meta/llama-3.3-70b-instruct-fp8-fast"

    var isValid: Bool {
        !accountID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !apiToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

enum AISettingsKeychain {
    private static let service = "com.davidyoyoyo.opal.ai-settings"
    private static let account = "cloudflare-workers-ai"

    static func load() throws -> CloudflareAISettings? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else {
            throw KeychainError(status: status)
        }
        return try JSONDecoder().decode(CloudflareAISettings.self, from: data)
    }

    static func save(_ settings: CloudflareAISettings?) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        guard let settings else {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else {
                throw KeychainError(status: status)
            }
            return
        }

        let data = try JSONEncoder().encode(settings)
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var insert = query
            insert[kSecValueData as String] = data
            let addStatus = SecItemAdd(insert as CFDictionary, nil)
            guard addStatus == errSecSuccess else { throw KeychainError(status: addStatus) }
        } else if status != errSecSuccess {
            throw KeychainError(status: status)
        }
    }
}

private struct KeychainError: LocalizedError {
    let status: OSStatus
    var errorDescription: String? {
        SecCopyErrorMessageString(status, nil) as String? ?? "Could not access the macOS Keychain."
    }
}

struct AISettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var accountID = ""
    @State private var apiToken = ""
    @State private var model = CloudflareAISettings.defaultModel
    @State private var errorMessage: String?
    @State private var isSaving = false
    @State private var hasStoredSettings = false

    let onSave: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("OPAL can use Cloudflare Workers AI to interpret research abstracts, classify public discussion posts, and write source-backed summaries. Without an AI provider, OPAL still retrieves raw research metadata and abstracts, but it will not invent opinion labels or percentages.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                Section("Cloudflare Workers AI") {
                    TextField("Account ID", text: $accountID)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("API token", text: $apiToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    TextField("Model ID", text: $model)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }

                Section {
                    Label(
                        hasStoredSettings ? "Credentials stored in Keychain" : "No AI credentials stored",
                        systemImage: hasStoredSettings ? "lock.shield.fill" : "lock"
                    )
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    Text("Your API token is stored in the macOS Keychain. It is not written into the OPAL repository or its research reports.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage).foregroundStyle(.red)
                    }
                }

                Section {
                    Button(isSaving ? "Saving…" : "Save and restart research engine") {
                        save()
                    }
                    .disabled(isSaving || accountID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || apiToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                              || model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                    if hasStoredSettings {
                        Button("Remove AI credentials", role: .destructive) {
                            remove()
                        }
                        .disabled(isSaving)
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("AI configuration")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            .task { load() }
        }
        .frame(minWidth: 480, minHeight: 470)
    }

    private func load() {
        do {
            if let stored = try AISettingsKeychain.load() {
                accountID = stored.accountID
                apiToken = stored.apiToken
                model = stored.model
                hasStoredSettings = true
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func save() {
        isSaving = true
        errorMessage = nil
        let settings = CloudflareAISettings(
            accountID: accountID.trimmingCharacters(in: .whitespacesAndNewlines),
            apiToken: apiToken.trimmingCharacters(in: .whitespacesAndNewlines),
            model: model.trimmingCharacters(in: .whitespacesAndNewlines)
        )
        do {
            try AISettingsKeychain.save(settings)
            hasStoredSettings = true
            onSave()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }

    private func remove() {
        isSaving = true
        errorMessage = nil
        do {
            try AISettingsKeychain.save(nil)
            hasStoredSettings = false
            accountID = ""
            apiToken = ""
            model = CloudflareAISettings.defaultModel
            onSave()
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
        isSaving = false
    }
}
