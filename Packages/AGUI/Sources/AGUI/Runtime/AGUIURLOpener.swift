import Foundation

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Error describing why an `openUrl` action failed validation or OS handoff.
public enum AGUIURLOpenError: Error, Equatable, LocalizedError, Sendable {
    case emptyURL
    case invalidURL(String)
    case blockedScheme(String)
    case openFailed(URL)

    public var errorDescription: String? {
        switch self {
        case .emptyURL:
            return "Cannot open an empty URL."
        case .invalidURL(let raw):
            return "Invalid URL '\(raw)'."
        case .blockedScheme(let scheme):
            return "Blocked disallowed URL scheme '\(scheme):'."
        case .openFailed(let url):
            return "Unable to open '\(url.absoluteString)'."
        }
    }
}

/// Injectable dependency responsible for handing off validated external URLs and custom app URL schemes to the OS.
/// Never reads `AGUISecureStore` or attaches bearer tokens—this is a pure OS handoff, not a `URLSession` fetch.
public protocol AGUIURLOpening: Sendable {
    /// Attempts to open `url` via the host platform and returns `true` when the OS accepted the handoff.
    @MainActor
    func open(_ url: URL) async -> Bool
}

/// Default platform URL opener and shared URL safety validator for `openUrl` actions and `link` nodes.
public final class AGUIURLOpener: AGUIURLOpening, Sendable {
    public static let shared = AGUIURLOpener()

    /// Dangerous or non-external schemes that are always rejected before OS handoff.
    public static let blockedSchemes: Set<String> = [
        "javascript",
        "vbscript",
        "data",
        "file",
        "blob",
        "about",
        "applewebdata"
    ]

    public init() {}

    /// Validates and parses an external URL or custom app deep-link scheme string.
    ///
    /// Security rules:
    /// - Rejects empty strings, ASCII control characters, and raw whitespace.
    /// - Requires a valid RFC 3986 scheme (`[A-Za-z][A-Za-z0-9+.-]*`).
    /// - Rejects all schemes in `blockedSchemes` (`javascript:`, `vbscript:`, `data:`, `file:`, `blob:`, `about:`, `applewebdata:`).
    /// - For `http:` and `https:`, requires a non-empty `host`.
    /// - For custom app schemes (e.g. `t3-thread://v2/...`, `shortcuts://...`, `mailto:...`, `tel:...`),
    ///   requires a non-empty target after `<scheme>:` (ignoring leading `//`).
    public static func validate(_ rawString: String) -> Result<URL, AGUIURLOpenError> {
        let trimmed = rawString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return .failure(.emptyURL)
        }

        // Reject ASCII control characters and raw whitespace to prevent scheme smuggling.
        for scalar in trimmed.unicodeScalars {
            if scalar.value <= 0x20 || scalar.value == 0x7F {
                return .failure(.invalidURL(trimmed))
            }
        }

        guard let colonIndex = trimmed.firstIndex(of: ":") else {
            return .failure(.invalidURL(trimmed))
        }

        let rawScheme = String(trimmed[..<colonIndex])
        guard Self.isValidRFC3986Scheme(rawScheme) else {
            return .failure(.invalidURL(trimmed))
        }

        let normalizedScheme = rawScheme.lowercased()
        if blockedSchemes.contains(normalizedScheme) {
            return .failure(.blockedScheme(normalizedScheme))
        }

        let afterColon = trimmed[trimmed.index(after: colonIndex)...]
        let strippedSlashes = afterColon.hasPrefix("//") ? afterColon.dropFirst(2) : afterColon
        guard !strippedSlashes.isEmpty else {
            return .failure(.invalidURL(trimmed))
        }

        guard let url = URL(string: trimmed),
              let parsedScheme = url.scheme?.lowercased(),
              parsedScheme == normalizedScheme else {
            return .failure(.invalidURL(trimmed))
        }

        if normalizedScheme == "http" || normalizedScheme == "https" {
            guard let host = url.host, !host.isEmpty else {
                return .failure(.invalidURL(trimmed))
            }
        }

        return .success(url)
    }

    /// Convenience helper returning a validated `URL` or `nil`.
    public static func validatedURL(_ rawString: String) -> URL? {
        if case .success(let url) = validate(rawString) {
            return url
        }
        return nil
    }

    @MainActor
    public func open(_ url: URL) async -> Bool {
        #if canImport(UIKit)
        return await UIApplication.shared.open(url, options: [:])
        #elseif canImport(AppKit)
        return NSWorkspace.shared.open(url)
        #else
        return false
        #endif
    }

    private static func isValidRFC3986Scheme(_ scheme: String) -> Bool {
        guard let first = scheme.unicodeScalars.first else { return false }
        let isFirstAlpha = (first.value >= 0x41 && first.value <= 0x5A)
            || (first.value >= 0x61 && first.value <= 0x7A)
        guard isFirstAlpha else { return false }

        for scalar in scheme.unicodeScalars.dropFirst() {
            let v = scalar.value
            let valid = (v >= 0x41 && v <= 0x5A) // A-Z
                || (v >= 0x61 && v <= 0x7A)      // a-z
                || (v >= 0x30 && v <= 0x39)      // 0-9
                || v == 0x2B                     // +
                || v == 0x2D                     // -
                || v == 0x2E                     // .
            if !valid {
                return false
            }
        }
        return true
    }
}
