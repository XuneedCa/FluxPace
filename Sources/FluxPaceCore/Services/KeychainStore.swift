import Foundation
import Security

public final class KeychainStore: @unchecked Sendable {
    private let service: String
    private let legacyServices: [String]
    private let fallbackFileURL: URL?

    public init(
        service: String = "com.fluxpace.app.apikeys",
        legacyServices: [String] = ["com.flowblock.app.apikeys"],
        fallbackFileURL: URL? = nil
    ) {
        self.service = service
        self.legacyServices = legacyServices
        self.fallbackFileURL = fallbackFileURL
    }

    public func saveAPIKey(_ key: String, for provider: AIProviderKind) {
        let account = "apikey.\(provider.rawValue)"
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)

        if trimmed.isEmpty {
            deleteAPIKey(for: provider)
            return
        }

        guard let data = trimmed.data(using: .utf8) else { return }

        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]

        let attributes: [String: Any] = [
            kSecValueData as String: data
        ]

        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus != errSecSuccess {
                saveFallbackKey(trimmed, account: account)
            }
        } else if status != errSecSuccess {
            saveFallbackKey(trimmed, account: account)
        }
    }

    public func loadAPIKey(for provider: AIProviderKind) -> String? {
        let account = "apikey.\(provider.rawValue)"
        for candidateService in [service] + legacyServices {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: candidateService,
                kSecAttrAccount as String: account,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne
            ]

            var result: AnyObject?
            let status = SecItemCopyMatching(query as CFDictionary, &result)
            if status == errSecSuccess,
               let data = result as? Data,
               let key = String(data: data, encoding: .utf8),
               !key.isEmpty {
                return key
            }
        }

        if let fallback = loadFallbackKey(account: account) {
            return fallback
        }

        // Check legacy FlowBlock fallback file if present
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let legacyFallback = appSupport.appendingPathComponent("FlowBlock/apikeys.fallback.json")
        return loadFallbackDict(url: legacyFallback)[account]
    }

    public func deleteAPIKey(for provider: AIProviderKind) {
        let account = "apikey.\(provider.rawValue)"
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        deleteFallbackKey(account: account)
    }

    // MARK: - Graceful Fallback for Ad-Hoc / Sandboxed Builds

    private func saveFallbackKey(_ key: String, account: String) {
        guard let url = fallbackFileURL else { return }
        var dict = loadFallbackDict(url: url)
        dict[account] = key
        if let data = try? JSONEncoder().encode(dict) {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: url, options: .atomic)
        }
    }

    private func loadFallbackKey(account: String) -> String? {
        guard let url = fallbackFileURL else { return nil }
        return loadFallbackDict(url: url)[account]
    }

    private func deleteFallbackKey(account: String) {
        guard let url = fallbackFileURL else { return }
        var dict = loadFallbackDict(url: url)
        dict.removeValue(forKey: account)
        if let data = try? JSONEncoder().encode(dict) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func loadFallbackDict(url: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: url),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        return dict
    }
}
