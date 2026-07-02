import Foundation
import Security

enum Credentials {

    // MARK: Claude Code OAuth access token
    // Claude Code on macOS stores creds as a generic password, service "Claude Code-credentials",
    // value = JSON { "claudeAiOauth": { "accessToken": ..., "expiresAt": <epoch ms> } }.
    // Fallback: ~/.claude/.credentials.json (used on Linux / some installs).

    // In-memory cache so we don't touch the Keychain on every 2-minute poll.
    // Re-reads only when there's no cache, the cached token has expired
    // (Claude Code may have written a fresh one), or after a 401
    // (invalidateOAuthCache).
    private static let cacheLock = NSLock()
    private static var cachedOAuth: (token: String, expiresAt: Date?)?

    static func claudeOAuthToken() -> (token: String, expired: Bool)? {
        cacheLock.lock()
        defer { cacheLock.unlock() }

        if let cached = cachedOAuth, cached.expiresAt.map({ $0 > Date() }) ?? true {
            return (cached.token, false)
        }

        guard let json = keychainString(service: "Claude Code-credentials") ?? credentialsFileContents(),
              let data = json.data(using: .utf8),
              let creds = try? JSONDecoder().decode(ClaudeCredentialsFile.self, from: data),
              let token = creds.claudeAiOauth?.accessToken else {
            cachedOAuth = nil
            return nil
        }
        let expiresAt = creds.claudeAiOauth?.expiresAt.map { Date(timeIntervalSince1970: $0 / 1000) }
        cachedOAuth = (token, expiresAt)
        let expired = expiresAt.map { $0 < Date() } ?? false
        return (token, expired)
    }

    static func invalidateOAuthCache() {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        cachedOAuth = nil
    }

    private static func credentialsFileContents() -> String? {
        let path = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/.credentials.json")
        return try? String(contentsOf: path, encoding: .utf8)
    }

    // MARK: Admin API key (stored by this app, in the user's Keychain)

    private static let adminService = "ClaudeBar-AdminAPIKey"

    static func adminKey() -> String? {
        let key = keychainString(service: adminService)
        return (key?.isEmpty == false) ? key : nil
    }

    static func saveAdminKey(_ key: String) {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        deleteKeychainItem(service: adminService)
        guard !trimmed.isEmpty, let data = trimmed.data(using: .utf8) else { return }
        let attrs: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: adminService,
            kSecAttrAccount as String: NSUserName(),
            kSecValueData as String: data,
        ]
        SecItemAdd(attrs as CFDictionary, nil)
    }

    // MARK: Keychain helpers

    private static func keychainString(service: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func deleteKeychainItem(service: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
        ]
        SecItemDelete(query as CFDictionary)
    }
}
