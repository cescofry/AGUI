import Foundation

/// Network controller wrapper enforcing `document.networkDomains` origin allowlisting
/// and injecting per-mini-app `AGUISecureStore` bearer tokens exclusively for allowlisted domains.
public final class AGUIDomainGuardNetworkController: AGUINetworkControlling, Sendable {
    public let appId: String
    public let allowedDomains: [String]
    public let secureStore: AGUISecureStore
    public let wrapped: any AGUINetworkControlling

    public init(
        appId: String,
        allowedDomains: [String],
        secureStore: AGUISecureStore = .shared,
        wrapped: any AGUINetworkControlling
    ) {
        self.appId = AGUISecureStore.normalizeAppId(appId)
        self.allowedDomains = allowedDomains
        self.secureStore = secureStore
        self.wrapped = wrapped
    }

    /// Wraps `wrapped` when `document.networkDomains` is declared (unless already guarded for this app).
    public static func wrapIfNeeded(
        document: AGUIDocument,
        secureStore: AGUISecureStore = .shared,
        wrapped: any AGUINetworkControlling
    ) -> any AGUINetworkControlling {
        guard !document.networkDomains.isEmpty,
              !(wrapped is AGUIDomainGuardNetworkController) else {
            return wrapped
        }
        return AGUIDomainGuardNetworkController(
            appId: document.id,
            allowedDomains: document.networkDomains,
            secureStore: secureStore,
            wrapped: wrapped
        )
    }

    /// Checks whether `url` matches at least one pattern in `allowedDomains`.
    /// Supports exact hostnames (`"api.example.com"`), wildcard subdomains (`"*.run.app"`),
    /// and optional host:port patterns (`"localhost:8080"`).
    public static func isAllowed(_ url: URL, allowedDomains: [String]) -> Bool {
        guard !allowedDomains.isEmpty else { return true }
        guard let rawHost = url.host?.lowercased(), !rawHost.isEmpty else { return false }
        let hostWithPort: String? = url.port.map { "\(rawHost):\($0)" }

        for rawPattern in allowedDomains {
            let pattern = rawPattern.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !pattern.isEmpty else { continue }
            if pattern == "*" {
                return true
            }
            if pattern.contains(":") {
                if let hostWithPort, hostWithPort == pattern {
                    return true
                }
                continue
            }
            if pattern.hasPrefix("*.") {
                let suffix = String(pattern.dropFirst(1)) // ".run.app"
                if rawHost.hasSuffix(suffix) && rawHost.count > suffix.count {
                    return true
                }
            } else if rawHost == pattern {
                return true
            }
        }
        return false
    }

    public func send(_ request: AGUINetworkRequest) async throws -> AGUINetworkResponse {
        let resolvedURL = try request.resolvedURL()

        if !allowedDomains.isEmpty {
            guard Self.isAllowed(resolvedURL, allowedDomains: allowedDomains) else {
                let host = resolvedURL.host ?? resolvedURL.absoluteString
                throw AGUINetworkError.transportError(
                    "Blocked network request to disallowed domain '\(host)'. Declare it in document.networkDomains."
                )
            }
        }

        var outgoing = request
        // Inject bearer token ONLY when domains are explicitly allowlisted and matched,
        // and no explicit Authorization header was already attached.
        if !allowedDomains.isEmpty,
           !outgoing.headers.keys.contains(where: { $0.caseInsensitiveCompare("Authorization") == .orderedSame }),
           let token = secureStore.token(forAppId: appId),
           !token.isEmpty {
            let formatted = token.lowercased().hasPrefix("bearer ") ? token : "Bearer \(token)"
            outgoing.headers["Authorization"] = formatted
        }

        return try await wrapped.send(outgoing)
    }
}
