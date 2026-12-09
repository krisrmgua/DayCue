import Foundation
import Security

/// Jira API token storage.
/// Prefers `~/Library/Application Support/DayCue/` (mode 0600) so ad-hoc rebuilds
/// do not re-prompt Keychain Always Allow. Falls back to legacy Keychain once to migrate.
enum JiraKeychain {
    static let tokenService = "app.daycue.jira-api-token"

    /// Legacy site Keychain item (read once for migration into Prefs).
    static let legacySiteService = "app.daycue.jira-site"

    static func apiToken(account email: String) -> String? {
        let trimmed = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let file = readTokenFile(), file.email.caseInsensitiveCompare(trimmed) == .orderedSame {
            return file.token
        }

        // One-time migrate from Keychain → file so future launches stay silent.
        if let legacy = keychainPassword(service: tokenService, account: trimmed) {
            _ = saveToken(legacy, account: trimmed)
            return legacy
        }
        return nil
    }

    static func legacySiteURL(account email: String) -> String? {
        keychainPassword(service: legacySiteService, account: email)
    }

    static func hasToken(account email: String) -> Bool {
        apiToken(account: email) != nil
    }

    /// Persist token to Application Support (not Keychain). Returns nil on success.
    @discardableResult
    static func saveToken(_ token: String, account email: String) -> String? {
        let trimmedEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedEmail.isEmpty else { return "Set Atlassian email first." }
        guard !trimmedToken.isEmpty else { return "Token is empty." }

        do {
            let dir = try supportDirectory()
            let url = dir.appendingPathComponent("jira-api-token.json")
            let payload: [String: String] = [
                "email": trimmedEmail,
                "token": trimmedToken
            ]
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted])
            try data.write(to: url, options: [.atomic])
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: url.path
            )
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    static func clearSavedToken() {
        let url = supportDirectoryURL()?.appendingPathComponent("jira-api-token.json")
        guard let url else { return }
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: - Private

    private static func readTokenFile() -> (email: String, token: String)? {
        guard let url = supportDirectoryURL()?.appendingPathComponent("jira-api-token.json"),
              let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: String],
              let email = obj["email"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              let token = obj["token"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !email.isEmpty, !token.isEmpty else {
            return nil
        }
        return (email, token)
    }

    private static func supportDirectoryURL() -> URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("DayCue", isDirectory: true)
    }

    private static func supportDirectory() throws -> URL {
        guard let url = supportDirectoryURL() else {
            throw CocoaError(.fileNoSuchFile)
        }
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static func keychainPassword(service: String, account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess,
              let data = item as? Data,
              let value = String(data: data, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !value.isEmpty else {
            return nil
        }
        return value
    }
}
