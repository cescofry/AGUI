import Foundation

/// Internal lifecycle-scoped timer scheduler owned by `AGUIStateStore`.
/// Automatically cancels all scheduled `Task`s when cancelled or deallocated.
final class AGUITimerScheduler {
    private var tasks: [String: Task<Void, Never>] = [:]

    deinit {
        cancelAll()
    }

    var activeTimerIDs: Set<String> {
        Set(tasks.keys)
    }

    func start(
        id: String,
        interval: Double,
        repeats: Bool,
        onFire: @escaping @MainActor () -> Void
    ) {
        cancel(id: id)
        let clampedSeconds = max(interval, 0.01)
        let nanoseconds = UInt64(clampedSeconds * 1_000_000_000)

        let task = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: nanoseconds)
                } catch {
                    break
                }
                guard !Task.isCancelled, let self else { break }
                if !repeats {
                    self.tasks.removeValue(forKey: id)
                }
                onFire()
                if !repeats {
                    break
                }
            }
        }
        tasks[id] = task
    }

    func cancel(id: String) {
        if let existing = tasks.removeValue(forKey: id) {
            existing.cancel()
        }
    }

    func cancelAll() {
        let running = tasks.values
        tasks.removeAll()
        for task in running {
            task.cancel()
        }
    }
}
