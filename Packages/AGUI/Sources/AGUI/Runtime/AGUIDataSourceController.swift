import Foundation
import Observation

/// Coordinates a cache-backed `AGUIDataSource` for `list` / `table` views.
///
/// Design invariant:
/// - Displayed rows are **always** derived synchronously by filtering the local cache (`cacheKey`)
///   against the live query (`queryBind`).
/// - Remote search results (even if delayed or arriving out of order) are merged/upserted into
///   the local cache deduplicated by `idKey`, and then re-filtered against the *current* live query,
///   so stale responses can never desynchronize the UI.
@Observable
public final class AGUIDataSourceController {
    public let dataSource: AGUIDataSource

    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    @ObservationIgnored private var inFlightTasks: [UInt64: Task<Void, Never>] = [:]
    @ObservationIgnored private var latestSequence: UInt64 = 0

    public init(dataSource: AGUIDataSource) {
        self.dataSource = dataSource
    }

    deinit {
        cancel()
    }

    /// Resolves a stable string identifier for an item using `idKey`, or returns `nil` if absent.
    public static func resolvedID(for item: AGUIValue, idKey: String) -> String? {
        if let raw = item.value(atPath: idKey), !raw.isNull {
            let text = raw.displayString.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                return text
            }
        }
        return nil
    }

    /// Synchronously filters `items` against `query` using case-insensitive multi-token matching
    /// across `filterFields` (or all scalar fields when `filterFields` is nil/empty).
    public static func filterItems(
        _ items: [AGUIValue],
        query: String,
        filterFields: [String]?,
        showAllWhenEmpty: Bool = true
    ) -> [AGUIValue] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return showAllWhenEmpty ? items : []
        }

        let tokens = trimmed
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard !tokens.isEmpty else {
            return showAllWhenEmpty ? items : []
        }

        return items.filter { item in
            let haystack = searchableText(for: item, filterFields: filterFields).lowercased()
            return tokens.allSatisfy { haystack.contains($0) }
        }
    }

    /// Merges `incoming` items into `existing` using `idKey` deduplication.
    public static func mergeCache(
        existing: [AGUIValue],
        incoming: [AGUIValue],
        idKey: String,
        strategy: AGUIDataSourceMergeStrategy = .upsert
    ) -> [AGUIValue] {
        switch strategy {
        case .replace:
            return deduplicate(incoming, idKey: idKey)

        case .upsert:
            var result = existing
            var indexByID: [String: Int] = [:]
            indexByID.reserveCapacity(existing.count)
            for (idx, item) in existing.enumerated() {
                if let id = resolvedID(for: item, idKey: idKey), indexByID[id] == nil {
                    indexByID[id] = idx
                }
            }

            for item in incoming {
                if let id = resolvedID(for: item, idKey: idKey) {
                    if let existingIndex = indexByID[id] {
                        result[existingIndex] = item
                    } else {
                        indexByID[id] = result.count
                        result.append(item)
                    }
                } else if !result.contains(item) {
                    result.append(item)
                }
            }
            return result
        }
    }

    /// Extracts an item array from a decoded JSON response using `resultsPath` or common collection wrappers.
    public static func extractItems(from responseValue: AGUIValue, resultsPath: String?) -> [AGUIValue] {
        if let resultsPath, !resultsPath.isEmpty {
            return responseValue.value(atPath: resultsPath)?.arrayValue ?? []
        }
        if let array = responseValue.arrayValue {
            return array
        }
        if case .object(let dict) = responseValue {
            if let items = dict["items"]?.arrayValue { return items }
            if let results = dict["results"]?.arrayValue { return results }
            if let places = dict["places"]?.arrayValue { return places }
            if let data = dict["data"]?.arrayValue { return data }
        }
        return []
    }

    /// Computes the currently displayed filtered items from `store`'s local cache and live query.
    public func filteredItems(from store: AGUIStateStore) -> [AGUIValue] {
        let cache = store.value(forPath: dataSource.cacheKey)?.arrayValue ?? []
        let query = currentQuery(in: store)
        return Self.filterItems(
            cache,
            query: query,
            filterFields: dataSource.filterFields,
            showAllWhenEmpty: dataSource.showAllWhenEmpty ?? true
        )
    }

    /// Synchronizes `displayedItemsKey` immediately and schedules a debounced remote fetch if configured.
    @MainActor
    public func syncQuery(
        store: AGUIStateStore,
        context: AGUIActionExecutionContext
    ) {
        updateDisplayedItemsState(in: store)

        guard let remote = dataSource.remote else { return }

        let trimmed = currentQuery(in: store).trimmingCharacters(in: .whitespacesAndNewlines)
        let minLength = max(remote.minQueryLength ?? 1, 0)

        debounceTask?.cancel()
        debounceTask = nil

        guard trimmed.count >= minLength else {
            latestSequence &+= 1
            if let loadingKey = remote.loadingKey, !loadingKey.isEmpty {
                store.set(loadingKey, to: .bool(false))
            }
            return
        }

        let debounceMs = max(remote.debounceMs ?? 250, 0)
        latestSequence &+= 1
        let sequence = latestSequence

        debounceTask = Task { @MainActor [weak self] in
            if debounceMs > 0 {
                do {
                    try await Task.sleep(nanoseconds: UInt64(debounceMs) * 1_000_000)
                } catch {
                    return
                }
            }
            guard !Task.isCancelled, let self, self.latestSequence == sequence else { return }

            let fetchTask = Task { @MainActor [weak self] in
                guard let self else { return }
                await self.performRemoteFetch(
                    query: trimmed,
                    sequence: sequence,
                    store: store,
                    context: context
                )
                self.inFlightTasks.removeValue(forKey: sequence)
            }
            self.inFlightTasks[sequence] = fetchTask
        }
    }

    /// Executes a single remote fetch for `query`, merges results into `cacheKey`,
    /// and re-filters against the live `queryBind` in `store`.
    @MainActor
    public func performRemoteFetch(
        query: String,
        sequence: UInt64? = nil,
        store: AGUIStateStore,
        context: AGUIActionExecutionContext
    ) async {
        guard let remote = dataSource.remote else { return }

        let resolvedSeq: UInt64
        if let sequence {
            resolvedSeq = sequence
            if sequence > latestSequence {
                latestSequence = sequence
            }
        } else {
            latestSequence &+= 1
            resolvedSeq = latestSequence
        }

        if let loadingKey = remote.loadingKey, !loadingKey.isEmpty {
            store.set(loadingKey, to: .bool(true))
        }
        if let errorKey = remote.errorKey, !errorKey.isEmpty {
            store.set(errorKey, to: .string(""))
        }

        let interpolatedURL = store.interpolate(remote.url, scope: context.scope)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var resolvedHeaders: [String: String] = [:]
        if let headers = remote.headers {
            for (k, v) in headers {
                resolvedHeaders[k] = store.interpolate(v, scope: context.scope)
            }
        }
        var params = remote.data?.resolve(from: store, scope: context.scope) ?? [:]
        let queryParamName = (remote.queryParam?.isEmpty == false) ? remote.queryParam! : "q"
        params[queryParamName] = .string(query)

        let request = AGUINetworkRequest(
            url: interpolatedURL,
            baseURL: context.sourceURL,
            method: remote.method ?? .get,
            headers: resolvedHeaders,
            parameters: params,
            encoding: remote.encoding ?? .automatic
        )

        let controller = context.networkController ?? AGUINetworkController.shared

        do {
            let response = try await controller.send(request)
            guard !Task.isCancelled else { return }

            let decoded = (try? JSONDecoder().decode(AGUIValue.self, from: response.data)) ?? .array([])
            let incomingItems = Self.extractItems(from: decoded, resultsPath: remote.resultsPath)
            let existingCache = store.value(forPath: dataSource.cacheKey)?.arrayValue ?? []
            let idKey = (dataSource.idKey?.isEmpty == false) ? dataSource.idKey! : "id"
            let strategy = remote.mergeStrategy ?? .upsert

            let merged = Self.mergeCache(
                existing: existingCache,
                incoming: incomingItems,
                idKey: idKey,
                strategy: strategy
            )

            var updates: [String: AGUIValue] = [
                dataSource.cacheKey: .array(merged)
            ]
            if resolvedSeq == latestSequence {
                if let loadingKey = remote.loadingKey, !loadingKey.isEmpty {
                    updates[loadingKey] = .bool(false)
                }
                if let errorKey = remote.errorKey, !errorKey.isEmpty {
                    updates[errorKey] = .string("")
                }
            }
            store.merge(updates)
            updateDisplayedItemsState(in: store)
        } catch is CancellationError {
            if resolvedSeq == latestSequence, let loadingKey = remote.loadingKey, !loadingKey.isEmpty {
                store.set(loadingKey, to: .bool(false))
            }
        } catch {
            if resolvedSeq == latestSequence {
                var updates: [String: AGUIValue] = [:]
                if let loadingKey = remote.loadingKey, !loadingKey.isEmpty {
                    updates[loadingKey] = .bool(false)
                }
                if let errorKey = remote.errorKey, !errorKey.isEmpty {
                    updates[errorKey] = .string(error.localizedDescription)
                }
                if !updates.isEmpty {
                    store.merge(updates)
                }
            }
        }
    }

    public func cancel() {
        latestSequence &+= 1
        debounceTask?.cancel()
        debounceTask = nil
        let tasks = inFlightTasks.values
        inFlightTasks.removeAll()
        for task in tasks {
            task.cancel()
        }
    }

    // MARK: - Private Helpers

    private func currentQuery(in store: AGUIStateStore) -> String {
        guard let queryBind = dataSource.queryBind, !queryBind.isEmpty else {
            return ""
        }
        return store.value(forPath: queryBind)?.displayString ?? ""
    }

    private func updateDisplayedItemsState(in store: AGUIStateStore) {
        guard let displayedKey = dataSource.displayedItemsKey, !displayedKey.isEmpty else { return }
        let items = filteredItems(from: store)
        store.set(displayedKey, to: .array(items))
    }

    private static func deduplicate(_ items: [AGUIValue], idKey: String) -> [AGUIValue] {
        var seen: Set<String> = []
        var result: [AGUIValue] = []
        result.reserveCapacity(items.count)
        for item in items {
            if let id = resolvedID(for: item, idKey: idKey) {
                if seen.insert(id).inserted {
                    result.append(item)
                }
            } else {
                result.append(item)
            }
        }
        return result
    }

    private static func searchableText(for item: AGUIValue, filterFields: [String]?) -> String {
        if let filterFields, !filterFields.isEmpty {
            return filterFields
                .compactMap { item.value(atPath: $0)?.displayString }
                .joined(separator: " ")
        }
        if case .object(let dict) = item {
            return dict.values.compactMap { value -> String? in
                switch value {
                case .string(let s): return s
                case .int(let i): return String(i)
                case .double(let d): return String(d)
                case .bool(let b): return b ? "true" : "false"
                default: return nil
                }
            }.joined(separator: " ")
        }
        return item.displayString
    }
}
