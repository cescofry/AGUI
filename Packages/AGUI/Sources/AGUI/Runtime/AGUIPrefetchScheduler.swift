import Foundation

/// Lifecycle-scoped background scheduler that warms upcoming external AGUI blocks (`screen`, `styles`, `node`, etc.)
/// after the current screen renders so subsequent navigations mount at 0ms from `AGUIBlockCache`.
public final class AGUIPrefetchScheduler: @unchecked Sendable {
    public let resolver: AGUIBlockResolver

    private let lock = NSLock()
    private var tasks: [String: Task<Void, Never>] = [:]
    private var completedKeys: Set<String> = []

    public init(resolver: AGUIBlockResolver = AGUIBlockResolver()) {
        self.resolver = resolver
    }

    deinit {
        cancelAll()
    }

    public var activePrefetchKeys: Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return Set(tasks.keys)
    }

    public var completedPrefetchKeys: Set<String> {
        lock.lock()
        defer { lock.unlock() }
        return completedKeys
    }

    /// Schedules background pre-caching for `references`, ordered by `priority` (`high` → `normal` → `low`).
    /// References already warm in `AGUIBlockCache` or currently in-flight are skipped automatically.
    public func schedule(
        _ references: [AGUIBlockReference],
        sourceURL: URL? = nil,
        networkController: any AGUINetworkControlling = AGUINetworkController.shared,
        delayNanoseconds: UInt64 = 0,
        onComplete: (@Sendable (AGUIBlockReference, Bool) -> Void)? = nil
    ) {
        guard !references.isEmpty else { return }

        let prioritized = references.sorted { lhs, rhs in
            (lhs.priority ?? .normal).sortRank < (rhs.priority ?? .normal).sortRank
        }

        for reference in prioritized {
            let key = AGUIBlockCache.cacheKey(for: reference, sourceURL: sourceURL)

            if resolver.cache.contains(reference, sourceURL: sourceURL) {
                lock.lock()
                completedKeys.insert(key)
                lock.unlock()
                onComplete?(reference, true)
                continue
            }

            lock.lock()
            if tasks[key] != nil {
                lock.unlock()
                continue
            }

            let taskPriority: TaskPriority = switch reference.priority ?? .normal {
            case .high: .userInitiated
            case .normal: .utility
            case .low: .background
            }

            let task = Task(priority: taskPriority) { [weak self, resolver] in
                if delayNanoseconds > 0 {
                    try? await Task.sleep(nanoseconds: delayNanoseconds)
                } else {
                    await Task.yield()
                }
                guard !Task.isCancelled else { return }

                let succeeded: Bool
                do {
                    _ = try await resolver.resolve(
                        reference,
                        sourceURL: sourceURL,
                        networkController: networkController,
                        policy: .cacheFirst
                    )
                    succeeded = true
                } catch {
                    succeeded = false
                }

                guard let self else { return }
                self.lock.lock()
                self.tasks.removeValue(forKey: key)
                if succeeded {
                    self.completedKeys.insert(key)
                }
                self.lock.unlock()
                onComplete?(reference, succeeded)
            }
            tasks[key] = task
            lock.unlock()
        }
    }

    /// Waits for all currently scheduled prefetch tasks to finish (useful in unit tests).
    public func waitForAll() async {
        while true {
            lock.lock()
            let current = Array(tasks.values)
            lock.unlock()
            if current.isEmpty {
                return
            }
            for task in current {
                await task.value
            }
        }
    }

    /// Cancels all pending/in-flight prefetch tasks (called on screen deactivation).
    public func cancelAll() {
        lock.lock()
        let running = Array(tasks.values)
        tasks.removeAll()
        lock.unlock()
        for task in running {
            task.cancel()
        }
    }
}
