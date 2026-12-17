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
            return "Bundled"
        case .url:
            return "URL"
        case .file:
            return "Imported"
        }
    }

    var systemImage: String {
        switch self {
        case .bundled:
            return "shippingbox.fill"
        case .url:
            return "link"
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

    var isBundled: Bool {
        source == .bundled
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

    init(
        storageURL: URL? = nil,
        bundle: Bundle = .main,
        networkController: any AGUINetworkControlling = AGUINetworkController.shared
    ) {
        self.bundle = bundle
        self.networkController = networkController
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
    func importJSONData(_ data: Data, source: PayloadSource) throws -> SavedPayload {
        let document = try AGUICoder.decode(data)
        let rawJSON = String(data: data, encoding: .utf8)
            ?? (try? String(data: AGUICoder.encode(document), encoding: .utf8))
            ?? ""

        // Ensure user-imported payloads never overwrite the bundled showcase slot.
        let savedID: String
        if payloads.contains(where: { $0.id == document.id && $0.isBundled }) {
            savedID = "\(document.id)-\(UUID().uuidString.prefix(8))"
        } else {
            savedID = document.id
        }

        let item = SavedPayload(
            id: savedID,
            document: document,
            rawJSON: rawJSON,
            source: source,
            addedAt: Date()
        )

        var userPayloads = payloads.filter { !$0.isBundled }
        userPayloads.removeAll { $0.id == item.id }
        userPayloads.insert(item, at: 0)

        try persist(userPayloads)
        reload()
        return item
    }

    @MainActor
    @discardableResult
    func importFromURL(_ rawURLString: String) async throws -> SavedPayload {
        let trimmed = rawURLString.trimmingCharacters(in: .whitespacesAndNewlines)
        let request = AGUINetworkRequest(url: trimmed, method: .get)

        let response: AGUINetworkResponse
        do {
            response = try await networkController.send(request)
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

        return try importJSONData(response.data, source: .url(trimmed))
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
