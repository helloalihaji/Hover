import Foundation
import Security

enum KeychainStoreError: LocalizedError {
    case unexpectedStatus(OSStatus)

    var errorDescription: String? {
        switch self {
        case .unexpectedStatus(let status):
            return "Keychain operation failed with status \(status)"
        }
    }
}

enum KeychainStore {
    private static let serviceName = "com.promptfloat.app.apikeys"
    private static let defaultsKeyPrefix = "storedAPIKey."

    static func readAPIKey(for provider: AIProvider) -> String {
        if let keychainValue = readFromKeychain(account: provider.rawValue), !keychainValue.isEmpty {
            purgeLegacyPlaintext(for: provider)
            return keychainValue
        }

        // One-time transparent migration from legacy plaintext storage into macOS Keychain
        if let legacy = readLegacyPlaintext(for: provider), !legacy.isEmpty {
            try? writeToKeychain(legacy, account: provider.rawValue)
            purgeLegacyPlaintext(for: provider)
            return legacy
        }

        return ""
    }

    static func saveAPIKey(_ key: String, for provider: AIProvider) throws {
        if key.isEmpty {
            try deleteFromKeychain(account: provider.rawValue)
        } else {
            try writeToKeychain(key, account: provider.rawValue)
        }
        purgeLegacyPlaintext(for: provider)
    }

    private static func readFromKeychain(account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8) else {
            return nil
        }
        return value
    }

    private static func writeToKeychain(_ value: String, account: String) throws {
        let encoded = Data(value.utf8)
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account,
        ]
        let attributes: [String: Any] = [
            kSecValueData as String: encoded,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]

        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attributes as CFDictionary)
        if updateStatus == errSecSuccess {
            return
        }
        if updateStatus != errSecItemNotFound {
            throw KeychainStoreError.unexpectedStatus(updateStatus)
        }

        var addQuery = baseQuery
        for (k, v) in attributes {
            addQuery[k] = v
        }
        let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
        guard addStatus == errSecSuccess else {
            throw KeychainStoreError.unexpectedStatus(addStatus)
        }
    }

    private static func deleteFromKeychain(account: String) throws {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: serviceName,
            kSecAttrAccount as String: account,
        ]
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw KeychainStoreError.unexpectedStatus(status)
        }
    }

    private static func defaultsKey(for provider: AIProvider) -> String {
        "\(defaultsKeyPrefix)\(provider.rawValue)"
    }

    private static func credentialsFileURL() -> URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return appSupport
            .appendingPathComponent("PromptFloat", isDirectory: true)
            .appendingPathComponent("credentials.json", isDirectory: false)
    }

    private static func readLegacyPlaintext(for provider: AIProvider) -> String? {
        if let fileURL = credentialsFileURL(),
           let data = try? Data(contentsOf: fileURL),
           let decoded = try? JSONDecoder().decode([String: String].self, from: data),
           let val = decoded[provider.rawValue], !val.isEmpty {
            return val
        }
        if let fallback = UserDefaults.standard.string(forKey: defaultsKey(for: provider)), !fallback.isEmpty {
            return fallback
        }
        return nil
    }

    private static func purgeLegacyPlaintext(for provider: AIProvider) {
        UserDefaults.standard.removeObject(forKey: defaultsKey(for: provider))
        guard let fileURL = credentialsFileURL(),
              FileManager.default.fileExists(atPath: fileURL.path) else {
            return
        }
        if let data = try? Data(contentsOf: fileURL),
           var decoded = try? JSONDecoder().decode([String: String].self, from: data) {
            decoded.removeValue(forKey: provider.rawValue)
            if decoded.isEmpty {
                try? FileManager.default.removeItem(at: fileURL)
            } else if let out = try? JSONEncoder().encode(decoded) {
                try? out.write(to: fileURL, options: .atomic)
            }
        } else {
            try? FileManager.default.removeItem(at: fileURL)
        }
    }
}
