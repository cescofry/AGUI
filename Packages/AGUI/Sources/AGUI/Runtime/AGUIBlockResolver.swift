import Foundation

/// Controls how `AGUIBlockResolver` interacts with `AGUIBlockCache` for unversioned block references.
public enum AGUIBlockFetchPolicy: Sendable {
    /// Returns any warm cached entry immediately without contacting the network; fetches only on miss.
    case cacheFirst
    /// Returns immutable versioned entries (`hash`/`version`) immediately; sends conditional `If-None-Match`
    /// requests for unversioned cached entries carrying an `ETag`, keeping the cached payload on HTTP `304`.
    case revalidate
}

/// Result returned when resolving a batch of `AGUIBlockReference` imports.
public struct AGUIBlockResolutionResult: Sendable {
    public var resolved: AGUIResolvedBlocks
    public var errors: [String: String]

    public init(resolved: AGUIResolvedBlocks = .empty, errors: [String: String] = [:]) {
        self.resolved = resolved
        self.errors = errors
    }
}

/// Fetches, verifies, caches, and merges externally referenced AGUI blocks with in-flight deduplication.
public final class AGUIBlockResolver: @unchecked Sendable {
    public let cache: AGUIBlockCache

    private let lock = NSLock()
    private var inFlightTasks: [String: Task<AGUIBlockPayload, Error>] = [:]

    public init(cache: AGUIBlockCache = .shared) {
        self.cache = cache
    }

    /// Synchronously resolves any already-warm imported blocks from `AGUIBlockCache` for 0ms first-frame rendering.
    public func resolveCachedSynchronously(
        _ references: [AGUIBlockReference],
        sourceURL: URL? = nil
    ) -> AGUIResolvedBlocks {
        guard !references.isEmpty else { return .empty }
        var resolved = AGUIResolvedBlocks()
        for reference in references {
            if let payload = cache.cachedPayload(for: reference, sourceURL: sourceURL, recordStat: false) {
                resolved.merge(payload, id: reference.id)
            }
        }
        return resolved
    }

    /// Resolves a single external block reference using `AGUIBlockCache`, in-flight deduplication,
    /// `If-None-Match` (`304`) revalidation, and optional `sha256:` integrity verification.
    public func resolve(
        _ reference: AGUIBlockReference,
        sourceURL: URL? = nil,
        networkController: any AGUINetworkControlling = AGUINetworkController.shared,
        policy: AGUIBlockFetchPolicy = .revalidate
    ) async throws -> AGUIBlockPayload {
        // 1. Immutable versioned references (`hash` or `version`) always short-circuit on cache hit.
        if reference.effectiveVersion != nil,
           let cached = cache.cachedPayload(for: reference, sourceURL: sourceURL) {
            return cached
        }

        // 2. For unversioned references under `.cacheFirst`, serve warm entries immediately.
        if policy == .cacheFirst,
           let cached = cache.cachedPayload(for: reference, sourceURL: sourceURL) {
            return cached
        }

        let cacheKey = AGUIBlockCache.cacheKey(for: reference, sourceURL: sourceURL)

        // 3. Deduplicate concurrent in-flight fetches for the same block key.
        let task: Task<AGUIBlockPayload, Error>
        lock.lock()
        if let existing = inFlightTasks[cacheKey] {
            task = existing
            lock.unlock()
        } else {
            let newTask = Task<AGUIBlockPayload, Error> { [cache] in
                try await Self.fetchAndCache(
                    reference: reference,
                    sourceURL: sourceURL,
                    cache: cache,
                    networkController: networkController
                )
            }
            inFlightTasks[cacheKey] = newTask
            task = newTask
            lock.unlock()
        }

        do {
            let payload = try await task.value
            clearInFlight(cacheKey: cacheKey)
            return payload
        } catch {
            clearInFlight(cacheKey: cacheKey)
            throw error
        }
    }

    /// Resolves a list of block references concurrently and merges them in declaration order.
    /// Failures on individual blocks are recorded in `errors` without discarding successfully resolved blocks.
    public func resolveAll(
        _ references: [AGUIBlockReference],
        sourceURL: URL? = nil,
        networkController: any AGUINetworkControlling = AGUINetworkController.shared,
        policy: AGUIBlockFetchPolicy = .cacheFirst
    ) async -> AGUIBlockResolutionResult {
        guard !references.isEmpty else {
            return AGUIBlockResolutionResult()
        }

        let indexedResults = await withTaskGroup(
            of: (Int, AGUIBlockReference, Result<AGUIBlockPayload, Error>).self
        ) { group in
            for (index, reference) in references.enumerated() {
                group.addTask { [self] in
                    do {
                        let payload = try await self.resolve(
                            reference,
                            sourceURL: sourceURL,
                            networkController: networkController,
                            policy: policy
                        )
                        return (index, reference, .success(payload))
                    } catch {
                        return (index, reference, .failure(error))
                    }
                }
            }

            var collected: [(Int, AGUIBlockReference, Result<AGUIBlockPayload, Error>)] = []
            for await item in group {
                collected.append(item)
            }
            return collected.sorted { $0.0 < $1.0 }
        }

        var resolved = AGUIResolvedBlocks()
        var errors: [String: String] = [:]
        for (_, reference, outcome) in indexedResults {
            switch outcome {
            case .success(let payload):
                resolved.merge(payload, id: reference.id)
            case .failure(let error):
                errors[reference.id] = error.localizedDescription
            }
        }
        return AGUIBlockResolutionResult(resolved: resolved, errors: errors)
    }

    // MARK: - Helpers

    private func clearInFlight(cacheKey: String) {
        lock.lock()
        inFlightTasks.removeValue(forKey: cacheKey)
        lock.unlock()
    }

    private static func fetchAndCache(
        reference: AGUIBlockReference,
        sourceURL: URL?,
        cache: AGUIBlockCache,
        networkController: any AGUINetworkControlling
    ) async throws -> AGUIBlockPayload {
        var headers = reference.headers ?? [:]
        let cachedETag = cache.etag(for: reference, sourceURL: sourceURL)
        if let cachedETag, !cachedETag.isEmpty,
           !headers.keys.contains(where: { $0.caseInsensitiveCompare("If-None-Match") == .orderedSame }) {
            headers["If-None-Match"] = cachedETag
        }
        if let cachedHeader = cache.cachedBlocksHeaderValue(),
           !headers.keys.contains(where: { $0.caseInsensitiveCompare(AGUIBlockCache.cachedBlocksHeaderName) == .orderedSame }) {
            headers[AGUIBlockCache.cachedBlocksHeaderName] = cachedHeader
        }

        let request = AGUINetworkRequest(
            url: reference.url,
            baseURL: sourceURL,
            method: .get,
            headers: headers
        )

        let response = try await networkController.send(request)
        let responseETag = Self.headerValue("ETag", in: response.headers)

        if response.statusCode == 304 {
            if let existing = cache.markRevalidated(
                for: reference,
                sourceURL: sourceURL,
                etag: responseETag
            ) {
                return existing
            }
            throw AGUINetworkError.httpError(statusCode: 304, responseBody: "Received 304 Not Modified without a cached block.")
        }

        try AGUIBlockCache.verifyIntegrity(data: response.data, for: reference)
        let payload = try AGUIBlockPayload.decode(
            from: response.data,
            expectedKind: reference.kind,
            blockId: reference.id
        )
        cache.store(
            payload: payload,
            rawData: response.data,
            for: reference,
            sourceURL: sourceURL,
            etag: responseETag
        )
        return payload
    }

    private static func headerValue(_ name: String, in headers: [String: String]) -> String? {
        headers.first(where: { $0.key.caseInsensitiveCompare(name) == .orderedSame })?.value
    }
}
