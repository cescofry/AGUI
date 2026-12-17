import Foundation
import Observation
import AGUI

enum PayloadSource: Codable, Equatable, Sendable {
    case bundled
    case url(String)
    case file(String)

    var badgeLabel: String {
        switch self {
        case .bundled:
            return "Sample"
        case .url:
            return "Live"
        case .file:
            return "Local"
        }
    }

    var systemImage: String {
        switch self {
        case .bundled:
            return "shippingbox.fill"
        case .url:
            return "bolt.horizontal.circle.fill"
        case .file:
            return "doc.fill"
        }
    }
}

struct SavedPayload: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let document: AGUIDocument
    let rawJSON: String
    let source: PayloadSource
    let addedAt: Date
    let etag: String?
    let lastUpdatedAt: Date?

    init(
        id: String,
        document: AGUIDocument,
        rawJSON: String,
        source: PayloadSource,
        addedAt: Date,
        etag: String? = nil,
        lastUpdatedAt: Date? = nil
    ) {
        self.id = id
        self.document = document
        self.rawJSON = rawJSON
        self.source = source
        self.addedAt = addedAt
        self.etag = etag
        self.lastUpdatedAt = lastUpdatedAt
    }

    var isBundled: Bool {
        source == .bundled
    }

    var isLiveURL: Bool {
        if case .url = source { return true }
        return false
    }

    var sourceURLString: String? {
        if case .url(let raw) = source { return raw }
        return nil
    }

    var hostLabel: String? {
        guard let raw = sourceURLString, let url = URL(string: raw) else { return nil }
        return url.host
    }

    var effectiveUpdatedAt: Date {
        lastUpdatedAt ?? addedAt
    }
}

enum PayloadRefreshOutcome: Equatable, Sendable {
    case updated(SavedPayload)
    case notModified(SavedPayload)
    case notLive
}

/// Parsed incoming `agui://` deep link or scanned QR URL ready for user confirmation and launch.
struct AGUIDeepLinkRequest: Identifiable, Equatable, Sendable {
    enum Mode: String, Equatable, Sendable {
        case open
        case install
    }

    let id = UUID()
    let mode: Mode
    let urlString: String
    let host: String

    /// Parses `agui://open?url=<encoded>`, `agui://install?url=<encoded>`, or direct `http(s)://...` URLs.
    static func parse(_ url: URL) -> AGUIDeepLinkRequest? {
        let scheme = url.scheme?.lowercased() ?? ""

        if scheme == "http" || scheme == "https" {
            guard let host = url.host, !host.isEmpty else { return nil }
            return AGUIDeepLinkRequest(mode: .open, urlString: url.absoluteString, host: host)
        }

        guard scheme == "agui" else { return nil }

        let action = (url.host ?? "").lowercased()
        let mode: Mode = (action == "install") ? .install : .open

        if let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let rawTarget = components.queryItems?.first(where: { $0.name.lowercased() == "url" })?.value {
            let trimmed = rawTarget.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let targetURL = URL(string: trimmed),
                  let targetScheme = targetURL.scheme?.lowercased(),
                  targetScheme == "http" || targetScheme == "https",
                  let host = targetURL.host, !host.isEmpty else {
                return nil
            }
            return AGUIDeepLinkRequest(mode: mode, urlString: targetURL.absoluteString, host: host)
        }

        return nil
    }

    /// Parses raw text from a QR code or pasted link (`agui://...` or `https://...`).
    static func parseScannedString(_ raw: String) -> AGUIDeepLinkRequest? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: trimmed) else { return nil }
        return parse(url)
    }
}

enum PayloadLibraryError: LocalizedError {
    case invalidURL(String)
    case httpError(statusCode: Int)
    case unreadableFile

    var errorDescription: String? {
        switch self {
        case .invalidURL(let raw):
            return "'\(raw)' is not a valid HTTP or HTTPS URL."
        case .httpError(let statusCode):
            return "Server returned HTTP status \(statusCode)."
        case .unreadableFile:
            return "Could not read the selected JSON file."
        }
    }
}

@Observable
final class PayloadLibraryStore {
    private(set) var payloads: [SavedPayload] = []

    private let storageURL: URL
    private let bundle: Bundle
    private let networkController: any AGUINetworkControlling
    private let blockCache: AGUIBlockCache

    init(
        storageURL: URL? = nil,
        bundle: Bundle = .main,
        networkController: any AGUINetworkControlling = AGUINetworkController.shared,
        blockCache: AGUIBlockCache = .shared
    ) {
        self.bundle = bundle
        self.networkController = networkController
        self.blockCache = blockCache
        if let storageURL {
            self.storageURL = storageURL
        } else {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.storageURL = base
                .appendingPathComponent("AGUI-Samples", isDirectory: true)
                .appendingPathComponent("saved-payloads.json")
        }
        reload()
    }

    var userPayloads: [SavedPayload] {
        payloads.filter { !$0.isBundled }
    }

    var bundledPayloads: [SavedPayload] {
        payloads.filter(\.isBundled)
    }

    var liveURLPayloads: [SavedPayload] {
        payloads.filter(\.isLiveURL)
    }

    func reload() {
        var loaded: [SavedPayload] = []
        if let bundled = loadBundledPayload(named: "showcase") {
            loaded.append(bundled)
        }
        if let v03Lab = loadBundledPayload(named: "v03-feature-lab") {
            loaded.append(v03Lab)
        }
        if let v04Lab = loadBundledPayload(named: "v04-feature-lab") {
            loaded.append(v04Lab)
        }
        loaded.append(contentsOf: loadPersistedPayloads())
        payloads = loaded
    }

    @discardableResult
    func importJSONData(
        _ data: Data,
        source: PayloadSource,
        etag: String? = nil,
        preservingID existingID: String? = nil
    ) throws -> SavedPayload {
        let document = try AGUICoder.decode(data)
        let rawJSON = String(data: data, encoding: .utf8)
            ?? (try? String(data: AGUICoder.encode(document), encoding: .utf8))
            ?? ""

        // Ensure user-imported payloads never overwrite bundled sample slots.
        let savedID: String
        if let existingID, !existingID.isEmpty {
            savedID = existingID
        } else if payloads.contains(where: { $0.id == document.id && $0.isBundled }) {
            savedID = "\(document.id)-\(UUID().uuidString.prefix(8))"
        } else {
            savedID = document.id
        }

        let now = Date()
        let existingAddedAt = payloads.first(where: { $0.id == savedID })?.addedAt
        let item = SavedPayload(
            id: savedID,
            document: document,
            rawJSON: rawJSON,
            source: source,
            addedAt: existingAddedAt ?? now,
            etag: etag,
            lastUpdatedAt: now
        )

        var currentUserPayloads = payloads.filter { !$0.isBundled }
        currentUserPayloads.removeAll { $0.id == item.id }
        currentUserPayloads.insert(item, at: 0)

        try persist(currentUserPayloads)
        reload()
        return item
    }

    @MainActor
    @discardableResult
    func importFromURL(_ rawURLString: String) async throws -> SavedPayload {
        let trimmed = rawURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        var headers: [String: String] = [:]
        if let cachedHeader = blockCache.cachedBlocksHeaderValue() {
            headers[AGUIBlockCache.cachedBlocksHeaderName] = cachedHeader
        }
        let request = AGUINetworkRequest(url: trimmed, method: .get, headers: headers)

        let response = try await sendMapped(request, rawURLString: rawURLString)
        let responseETag = Self.etagHeader(in: response.headers)
        return try importJSONData(response.data, source: .url(trimmed), etag: responseETag)
    }

    /// Revalidates a live URL-backed app using `If-None-Match` (`304 Not Modified`) and updates its cached snapshot on `200`.
    @MainActor
    @discardableResult
    func refresh(_ payload: SavedPayload) async throws -> PayloadRefreshOutcome {
        guard case .url(let rawURLString) = payload.source else {
            return .notLive
        }

        var headers: [String: String] = [:]
        if let etag = payload.etag, !etag.isEmpty {
            headers["If-None-Match"] = etag
        }
        if let cachedHeader = blockCache.cachedBlocksHeaderValue() {
            headers[AGUIBlockCache.cachedBlocksHeaderName] = cachedHeader
        }
        let request = AGUINetworkRequest(url: rawURLString, method: .get, headers: headers)
        let response = try await sendMapped(request, rawURLString: rawURLString)
        let responseETag = Self.etagHeader(in: response.headers) ?? payload.etag

        if response.statusCode == 304 {
            let refreshed = SavedPayload(
                id: payload.id,
                document: payload.document,
                rawJSON: payload.rawJSON,
                source: payload.source,
                addedAt: payload.addedAt,
                etag: responseETag,
                lastUpdatedAt: Date()
            )
            var currentUserPayloads = payloads.filter { !$0.isBundled }
            if let idx = currentUserPayloads.firstIndex(where: { $0.id == payload.id }) {
                currentUserPayloads[idx] = refreshed
                try persist(currentUserPayloads)
                reload()
            }
            return .notModified(refreshed)
        }

        let updated = try importJSONData(
            response.data,
            source: .url(rawURLString),
            etag: responseETag,
            preservingID: payload.id
        )
        return .updated(updated)
    }

    /// Refreshes all installed live URL apps, returning how many received updated payloads.
    @MainActor
    @discardableResult
    func refreshAllLiveApps() async -> Int {
        let targets = liveURLPayloads
        var updatedCount = 0
        for item in targets {
            if let outcome = try? await refresh(item),
               case .updated = outcome {
                updatedCount += 1
            }
        }
        return updatedCount
    }

    @discardableResult
    func importFromFile(at url: URL) throws -> SavedPayload {
        let accessed = url.startAccessingSecurityScopedResource()
        defer {
            if accessed {
                url.stopAccessingSecurityScopedResource()
            }
        }
        guard let data = try? Data(contentsOf: url) else {
            throw PayloadLibraryError.unreadableFile
        }
        return try importJSONData(data, source: .file(url.lastPathComponent))
    }

    var hasUserPayloads: Bool {
        payloads.contains { !$0.isBundled }
    }

    func delete(_ payload: SavedPayload) {
        guard !payload.isBundled else { return }
        delete(ids: [payload.id])
    }

    func delete(ids: Set<String>) {
        guard !ids.isEmpty else { return }
        let remaining = payloads.filter { !$0.isBundled && !ids.contains($0.id) }
        try? persist(remaining)
        reload()
    }

    // MARK: - Private Helpers

    private func sendMapped(_ request: AGUINetworkRequest, rawURLString: String) async throws -> AGUINetworkResponse {
        do {
            return try await networkController.send(request)
        } catch let networkError as AGUINetworkError {
            switch networkError {
            case .invalidURL, .unsupportedURLScheme:
                throw PayloadLibraryError.invalidURL(rawURLString)
            case .httpError(let statusCode, _):
                throw PayloadLibraryError.httpError(statusCode: statusCode)
            default:
                throw networkError
            }
        }
    }

    private static func etagHeader(in headers: [String: String]) -> String? {
        headers.first(where: { $0.key.caseInsensitiveCompare("ETag") == .orderedSame })?.value
    }

    private func loadBundledPayload(named resourceName: String) -> SavedPayload? {
        guard let url = bundle.url(forResource: resourceName, withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let document = try? AGUICoder.decode(data),
              let rawJSON = String(data: data, encoding: .utf8) else {
            return nil
        }

        return SavedPayload(
            id: document.id,
            document: document,
            rawJSON: rawJSON,
            source: .bundled,
            addedAt: .distantPast
        )
    }

    private func loadPersistedPayloads() -> [SavedPayload] {
        guard let data = try? Data(contentsOf: storageURL),
              let decoded = try? JSONDecoder().decode([SavedPayload].self, from: data) else {
            return []
        }
        return decoded
    }

    private func persist(_ userPayloads: [SavedPayload]) throws {
        let directory = storageURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(userPayloads)
        try data.write(to: storageURL, options: .atomic)
    }
}
