import Foundation
#if canImport(Security)
import Security
#endif

/// Per-mini-app secure token storage (Keychain-backed on Apple platforms, with an in-memory mode for unit tests).
/// Auth tokens stored here are never exposed to `AGUIStateStore` or `{{...}}` string interpolation—they are
/// injected exclusively into `Authorization` headers by `AGUIDomainGuardNetworkController` for allowlisted origins.
public final class AGUISecureStore: @unchecked Sendable {
    public enum StorageBackend: Sendable {
        case keychain(service: String = "com.agui.securestore")
        case inMemory
    }

    public static let shared = AGUISecureStore(backend: .keychain(service: "com.agui.securestore"))
    public static let defaultTokenKey = "default"

    public static func inMemory() -> AGUISecureStore {
        AGUISecureStore(backend: .inMemory)
    }

    private let backend: StorageBackend
    private let lock = NSLock()
    private var memoryTokens: [String: String] = [:]

    public init(backend: StorageBackend = .keychain(service: "com.agui.securestore")) {
        self.backend = backend
    }

    /// Normalizes a document or embedded screen ID (`"com.example.app#detail"` → `"com.example.app"`)
    /// so every screen inside a mini-app shares one isolated secret namespace.
    public static func normalizeAppId(_ raw: String) -> String {
        AGUIPermissionManager.normalizeAppId(raw)
    }

    private static func accountKey(appId: String, key: String) -> String {
        let normalized = normalizeAppId(appId)
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        return "\(normalized)::\(trimmedKey.isEmpty ? defaultTokenKey : trimmedKey)"
    }

    /// Stores a secret auth token scoped to `appId` (pass `nil` or empty string to remove it).
    public func setToken(_ token: String?, forAppId appId: String, key: String = defaultTokenKey) {
        let account = Self.accountKey(appId: appId, key: key)
        guard let token = token?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty else {
            clearToken(forAppId: appId, key: key)
            return
        }

        switch backend {
        case .inMemory:
            lock.withLock { memoryTokens[account] = token }

        case .keychain(let service):
            #if canImport(Security)
            lock.withLock {
                let deleteQuery: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: service,
                    kSecAttrAccount as String: account
                ]
                SecItemDelete(deleteQuery as CFDictionary)

                let addQuery: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: service,
                    kSecAttrAccount as String: account,
                    kSecValueData as String: Data(token.utf8),
                    kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
                ]
                SecItemAdd(addQuery as CFDictionary, nil)
            }
            #else
            lock.withLock { memoryTokens[account] = token }
            #endif
        }
    }

    /// Reads the stored auth token scoped to `appId`, or `nil` if absent.
    public func token(forAppId appId: String, key: String = defaultTokenKey) -> String? {
        let account = Self.accountKey(appId: appId, key: key)
        switch backend {
        case .inMemory:
            return lock.withLock { memoryTokens[account] }

        case .keychain(let service):
            #if canImport(Security)
            return lock.withLock {
                let query: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: service,
                    kSecAttrAccount as String: account,
                    kSecReturnData as String: true,
                    kSecMatchLimit as String: kSecMatchLimitOne
                ]
                var result: AnyObject?
                let status = SecItemCopyMatching(query as CFDictionary, &result)
                guard status == errSecSuccess,
                      let data = result as? Data,
                      let value = String(data: data, encoding: .utf8) else {
                    return nil
                }
                return value
            }
            #else
            return lock.withLock { memoryTokens[account] }
            #endif
        }
    }

    /// Removes a specific stored auth token scoped to `appId`.
    public func clearToken(forAppId appId: String, key: String = defaultTokenKey) {
        let account = Self.accountKey(appId: appId, key: key)
        switch backend {
        case .inMemory:
            _ = lock.withLock { memoryTokens.removeValue(forKey: account) }

        case .keychain(let service):
            #if canImport(Security)
            lock.withLock {
                let query: [String: Any] = [
                    kSecClass as String: kSecClassGenericPassword,
                    kSecAttrService as String: service,
                    kSecAttrAccount as String: account
                ]
                SecItemDelete(query as CFDictionary)
            }
            #else
            _ = lock.withLock { memoryTokens.removeValue(forKey: account) }
            #endif
        }
    }

    /// Removes all in-memory tokens (or the default Keychain token) for `appId`.
    public func clearAllTokens(forAppId appId: String) {
        let prefix = "\(Self.normalizeAppId(appId))::"
        switch backend {
        case .inMemory:
            lock.withLock {
                memoryTokens = memoryTokens.filter { !$0.key.hasPrefix(prefix) }
            }
        case .keychain:
            clearToken(forAppId: appId, key: Self.defaultTokenKey)
        }
    }
}
