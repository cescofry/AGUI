import CryptoKit
import Foundation

/// Persisted metadata describing a cached external AGUI block.
public struct AGUICachedBlockMetadata: Codable, Equatable, Identifiable, Sendable {
    public var cacheKey: String
    public var id: String
    public var kind: AGUIBlockKind
    public var url: String
    public var version: String?
    public var etag: String?
    public var byteCount: Int
    public var cachedAt: Date
    public var lastAccessedAt: Date

    public init(
        cacheKey: String,
        id: String,
        kind: AGUIBlockKind,
        url: String,
        version: String? = nil,
        etag: String? = nil,
        byteCount: Int,
        cachedAt: Date = Date(),
        lastAccessedAt: Date = Date()
    ) {
        self.cacheKey = cacheKey
        self.id = id
        self.kind = kind
        self.url = url
        self.version = version
        self.etag = etag
        self.byteCount = byteCount
        self.cachedAt = cachedAt
        self.lastAccessedAt = lastAccessedAt
    }

    public var cacheToken: String {
        if let version, !version.isEmpty {
            return "\(id)@\(version)"
        }
        if let etag, !etag.isEmpty {
            let trimmed = etag.trimmingCharacters(in: CharacterSet(charactersIn: "\""))
            return "\(id)@\(trimmed)"
        }
        return id
    }
}

/// Snapshot statistics for `AGUIBlockCache` diagnostics and Inspector views.
public struct AGUIBlockCacheStats: Equatable, Sendable {
    public var hits: Int
    public var misses: Int
    public var revalidated304Count: Int
    public var entryCount: Int
    public var totalBytes: Int

    public init(
        hits: Int = 0,
        misses: Int = 0,
        revalidated304Count: Int = 0,
        entryCount: Int = 0,
        totalBytes: Int = 0
    ) {
        self.hits = hits
        self.misses = misses
        self.revalidated304Count = revalidated304Count
        self.entryCount = entryCount
        self.totalBytes = totalBytes
    }
}

/// Thread-safe memory + disk cache for externally referenced AGUI blocks (`styles`, `artifacts`, `actions`, `node`, `screen`).
/// Provides synchronous 0ms lookup for warm blocks on the main thread alongside ETag/hash persistence and header generation.
public final class AGUIBlockCache: @unchecked Sendable {
    public static let cachedBlocksHeaderName = "X-AGUI-Cached-Blocks"
    public static let shared = AGUIBlockCache(directoryURL: AGUIBlockCache.defaultDirectoryURL())

    private struct StoredEntry {
        var metadata: AGUICachedBlockMetadata
        var rawData: Data
        var payload: AGUIBlockPayload
    }

    private struct DiskIndex: Codable {
        var entries: [String: AGUICachedBlockMetadata]
    }

    private let lock = NSLock()
    private let directoryURL: URL?
    private var entriesByKey: [String: StoredEntry] = [:]
    private var latestKeyByIdAndKind: [String: String] = [:]
    private var hits: Int = 0
    private var misses: Int = 0
    private var revalidated304Count: Int = 0
    private var observers: [UUID: @Sendable () -> Void] = [:]

    /// Creates a block cache backed by `directoryURL` (or an ephemeral in-memory cache when `directoryURL` is `nil`).
    public init(directoryURL: URL? = nil) {
        self.directoryURL = directoryURL
        loadDiskIndex()
    }

    public static func defaultDirectoryURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("AGUI", isDirectory: true)
            .appendingPathComponent("BlockCache", isDirectory: true)
    }

    /// Computes a deterministic storage key for a block reference.
    public static func cacheKey(for reference: AGUIBlockReference, sourceURL: URL?) -> String {
        let resolvedURL = Self.resolvedURLString(for: reference.url, sourceURL: sourceURL)
        if let version = reference.effectiveVersion {
            return "\(reference.kind.rawValue)|\(reference.id)|\(version)"
        }
        return "\(reference.kind.rawValue)|\(reference.id)|\(resolvedURL)"
    }

    /// Computes `sha256:<lowercase-hex>` for integrity verification.
    public static func sha256Digest(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "sha256:\(hex)"
    }

    /// Verifies `reference.hash` when formatted as `sha256:<hex>`.
    public static func verifyIntegrity(data: Data, for reference: AGUIBlockReference) throws {
        guard let expected = reference.hash?.trimmingCharacters(in: .whitespacesAndNewlines),
              expected.lowercased().hasPrefix("sha256:") else {
            return
        }
        let actual = sha256Digest(of: data)
        if actual.lowercased() != expected.lowercased() {
            throw AGUIBlockError.integrityMismatch(
                blockId: reference.id,
                expected: expected,
                actual: actual
            )
        }
    }

    // MARK: - Synchronous Lookup (0ms)

    /// Returns a warm cached block payload for `reference` if present, updating hit/miss statistics.
    public func cachedPayload(
        for reference: AGUIBlockReference,
        sourceURL: URL? = nil,
        recordStat: Bool = true
    ) -> AGUIBlockPayload? {
        let key = Self.cacheKey(for: reference, sourceURL: sourceURL)
        lock.lock()
        defer { lock.unlock() }

        if var entry = entriesByKey[key] {
            entry.metadata.lastAccessedAt = Date()
            entriesByKey[key] = entry
            if recordStat {
                hits += 1
            }
            return entry.payload
        }

        if recordStat {
            misses += 1
        }
        return nil
    }

    /// Returns true if a block matching `reference` is already warm in the cache without mutating stats.
    public func contains(_ reference: AGUIBlockReference, sourceURL: URL? = nil) -> Bool {
        let key = Self.cacheKey(for: reference, sourceURL: sourceURL)
        lock.lock()
        defer { lock.unlock() }
        return entriesByKey[key] != nil
    }

    /// Returns the stored `ETag` (if any) for `reference` so callers can issue conditional `If-None-Match` requests.
    public func etag(for reference: AGUIBlockReference, sourceURL: URL? = nil) -> String? {
        let key = Self.cacheKey(for: reference, sourceURL: sourceURL)
        lock.lock()
        defer { lock.unlock() }
        return entriesByKey[key]?.metadata.etag
    }

    /// Returns the most recently cached payload for a logical block `id` and `kind` (0ms lookup).
    public func cachedPayload(id: String, kind: AGUIBlockKind) -> AGUIBlockPayload? {
        let indexKey = Self.idKindKey(id: id, kind: kind)
        lock.lock()
        defer { lock.unlock() }
        guard let storageKey = latestKeyByIdAndKind[indexKey],
              var entry = entriesByKey[storageKey] else {
            return nil
        }
        entry.metadata.lastAccessedAt = Date()
        entriesByKey[storageKey] = entry
        hits += 1
        return entry.payload
    }

    /// Convenience 0ms lookup for a pre-cached screen block by logical `id`.
    public func cachedScreen(id: String) -> AGUIScreen? {
        guard case .screen(let screen) = cachedPayload(id: id, kind: .screen) else {
            return nil
        }
        return screen
    }

    /// Convenience 0ms lookup for a pre-cached node block by logical `id`.
    public func cachedNode(id: String) -> AGUINode? {
        guard case .node(let node) = cachedPayload(id: id, kind: .node) else {
            return nil
        }
        return node
    }

    // MARK: - Storage & Revalidation

    /// Stores a validated block payload in memory and persists it atomically to disk when configured.
    @discardableResult
    public func store(
        payload: AGUIBlockPayload,
        rawData: Data,
        for reference: AGUIBlockReference,
        sourceURL: URL? = nil,
        etag: String? = nil
    ) -> AGUICachedBlockMetadata {
        let key = Self.cacheKey(for: reference, sourceURL: sourceURL)
        let resolvedURL = Self.resolvedURLString(for: reference.url, sourceURL: sourceURL)
        let now = Date()
        let metadata = AGUICachedBlockMetadata(
            cacheKey: key,
            id: reference.id,
            kind: reference.kind,
            url: resolvedURL,
            version: reference.effectiveVersion,
            etag: etag,
            byteCount: rawData.count,
            cachedAt: now,
            lastAccessedAt: now
        )
        let entry = StoredEntry(metadata: metadata, rawData: rawData, payload: payload)

        lock.lock()
        entriesByKey[key] = entry
        latestKeyByIdAndKind[Self.idKindKey(id: reference.id, kind: reference.kind)] = key
        persistEntryLocked(entry)
        let callbacks = Array(observers.values)
        lock.unlock()

        for callback in callbacks {
            callback()
        }
        return metadata
    }

    /// Records a successful HTTP `304 Not Modified` revalidation and updates the entry's timestamp/ETag.
    public func markRevalidated(
        for reference: AGUIBlockReference,
        sourceURL: URL? = nil,
        etag: String? = nil
    ) -> AGUIBlockPayload? {
        let key = Self.cacheKey(for: reference, sourceURL: sourceURL)
        lock.lock()
        guard var entry = entriesByKey[key] else {
            lock.unlock()
            return nil
        }
        if let etag, !etag.isEmpty {
            entry.metadata.etag = etag
        }
        entry.metadata.lastAccessedAt = Date()
        entriesByKey[key] = entry
        revalidated304Count += 1
        hits += 1
        persistIndexLocked()
        let payload = entry.payload
        let callbacks = Array(observers.values)
        lock.unlock()

        for callback in callbacks {
            callback()
        }
        return payload
    }

    // MARK: - Header Generation & Diagnostics

    /// Formats the compact `X-AGUI-Cached-Blocks` header value (most recently used entries first).
    public func cachedBlocksHeaderValue(maxTokens: Int = 64) -> String? {
        lock.lock()
        let sorted = entriesByKey.values
            .map(\.metadata)
            .sorted { $0.lastAccessedAt > $1.lastAccessedAt }
        lock.unlock()

        guard !sorted.isEmpty else { return nil }
        var seen: Set<String> = []
        var tokens: [String] = []
        tokens.reserveCapacity(min(sorted.count, maxTokens))
        for item in sorted {
            let token = item.cacheToken
            if seen.insert(token).inserted {
                tokens.append(token)
                if tokens.count >= maxTokens {
                    break
                }
            }
        }
        return tokens.isEmpty ? nil : tokens.joined(separator: ",")
    }

    /// Returns metadata for all cached blocks sorted by most recently accessed.
    public func allEntries() -> [AGUICachedBlockMetadata] {
        lock.lock()
        let list = entriesByKey.values.map(\.metadata)
        lock.unlock()
        return list.sorted { $0.lastAccessedAt > $1.lastAccessedAt }
    }

    /// Returns `true` when no external blocks are currently stored in the cache.
    public var isEmpty: Bool {
        lock.withLock { entriesByKey.isEmpty }
    }

    /// Returns current hit/miss/304/size statistics.
    public func stats() -> AGUIBlockCacheStats {
        lock.lock()
        defer { lock.unlock() }
        let bytes = entriesByKey.values.reduce(0) { $0 + $1.metadata.byteCount }
        return AGUIBlockCacheStats(
            hits: hits,
            misses: misses,
            revalidated304Count: revalidated304Count,
            entryCount: entriesByKey.count,
            totalBytes: bytes
        )
    }

    /// Removes a specific cached block by cache key.
    public func remove(cacheKey: String) {
        lock.lock()
        if let removed = entriesByKey.removeValue(forKey: cacheKey) {
            removeBlobLocked(for: cacheKey)
            let indexKey = Self.idKindKey(id: removed.metadata.id, kind: removed.metadata.kind)
            if latestKeyByIdAndKind[indexKey] == cacheKey {
                latestKeyByIdAndKind.removeValue(forKey: indexKey)
                if let replacement = entriesByKey.values
                    .filter({ $0.metadata.id == removed.metadata.id && $0.metadata.kind == removed.metadata.kind })
                    .sorted(by: { $0.metadata.lastAccessedAt > $1.metadata.lastAccessedAt })
                    .first {
                    latestKeyByIdAndKind[indexKey] = replacement.metadata.cacheKey
                }
            }
            persistIndexLocked()
        }
        let callbacks = Array(observers.values)
        lock.unlock()

        for callback in callbacks {
            callback()
        }
    }

    /// Clears all cached blocks from memory and disk and resets statistics.
    public func clearAll() {
        lock.lock()
        entriesByKey.removeAll()
        latestKeyByIdAndKind.removeAll()
        hits = 0
        misses = 0
        revalidated304Count = 0
        if let directoryURL {
            try? FileManager.default.removeItem(at: directoryURL)
        }
        let callbacks = Array(observers.values)
        lock.unlock()

        for callback in callbacks {
            callback()
        }
    }

    /// Registers a change observer invoked whenever blocks are stored, revalidated, or removed.
    @discardableResult
    public func addObserver(_ observer: @escaping @Sendable () -> Void) -> UUID {
        let token = UUID()
        lock.lock()
        observers[token] = observer
        lock.unlock()
        return token
    }

    public func removeObserver(_ token: UUID) {
        lock.lock()
        observers.removeValue(forKey: token)
        lock.unlock()
    }

    // MARK: - Disk Persistence

    private static func idKindKey(id: String, kind: AGUIBlockKind) -> String {
        "\(kind.rawValue)|\(id)"
    }

    private static func resolvedURLString(for rawURL: String, sourceURL: URL?) -> String {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if let sourceURL, let relative = URL(string: trimmed, relativeTo: sourceURL)?.absoluteURL {
            return relative.absoluteString
        }
        return trimmed
    }

    private static func blobFilename(for cacheKey: String) -> String {
        let digest = SHA256.hash(data: Data(cacheKey.utf8))
        let hex = digest.map { String(format: "%02x", $0) }.joined()
        return "\(hex).json"
    }

    private func indexFileURL() -> URL? {
        directoryURL?.appendingPathComponent("index.json")
    }

    private func blobFileURL(for cacheKey: String) -> URL? {
        directoryURL?
            .appendingPathComponent("blobs", isDirectory: true)
            .appendingPathComponent(Self.blobFilename(for: cacheKey))
    }

    private func loadDiskIndex() {
        guard let indexURL = indexFileURL(),
              let indexData = try? Data(contentsOf: indexURL),
              let index = try? JSONDecoder().decode(DiskIndex.self, from: indexData) else {
            return
        }

        lock.lock()
        defer { lock.unlock() }
        for (key, metadata) in index.entries {
            guard let blobURL = blobFileURL(for: key),
                  let rawData = try? Data(contentsOf: blobURL),
                  let payload = try? AGUIBlockPayload.decode(
                      from: rawData,
                      expectedKind: metadata.kind,
                      blockId: metadata.id
                  ) else {
                continue
            }
            entriesByKey[key] = StoredEntry(metadata: metadata, rawData: rawData, payload: payload)
            let idKey = Self.idKindKey(id: metadata.id, kind: metadata.kind)
            if let existingKey = latestKeyByIdAndKind[idKey],
               let existing = entriesByKey[existingKey],
               existing.metadata.lastAccessedAt > metadata.lastAccessedAt {
                continue
            }
            latestKeyByIdAndKind[idKey] = key
        }
    }

    private func persistEntryLocked(_ entry: StoredEntry) {
        guard let directoryURL, let blobURL = blobFileURL(for: entry.metadata.cacheKey) else {
            return
        }
        let blobsDir = directoryURL.appendingPathComponent("blobs", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: blobsDir, withIntermediateDirectories: true)
            try entry.rawData.write(to: blobURL, options: .atomic)
            persistIndexLocked()
        } catch {
            // Disk persistence is best-effort; in-memory cache remains authoritative.
        }
    }

    private func persistIndexLocked() {
        guard let directoryURL, let indexURL = indexFileURL() else { return }
        let index = DiskIndex(entries: entriesByKey.mapValues(\.metadata))
        do {
            try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(index)
            try data.write(to: indexURL, options: .atomic)
        } catch {
            // Best-effort persistence.
        }
    }

    private func removeBlobLocked(for cacheKey: String) {
        guard let blobURL = blobFileURL(for: cacheKey) else { return }
        try? FileManager.default.removeItem(at: blobURL)
    }
}
