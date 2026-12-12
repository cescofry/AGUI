import Foundation

/// Internal lifecycle-scoped async request scheduler owned by `AGUIStateStore`.
/// Tracks active request tasks and monotonic sequence numbers per request ID so
/// out-of-order / stale completions never overwrite newer state and all in-flight
/// requests cancel cleanly when a screen deactivates or deallocates.
final class AGUIRequestScheduler {
    private var tasks: [String: Task<Void, Never>] = [:]
    private var sequences: [String: UInt64] = [:]

    deinit {
        cancelAll()
    }

    var activeRequestIDs: Set<String> {
        Set(tasks.keys)
    }

    func run(
        id: String?,
        cancelPrevious: Bool,
        operation: @escaping @MainActor (_ isCurrent: @escaping @MainActor () -> Bool) async -> Void
    ) {
        let key = (id?.isEmpty == false) ? id! : UUID().uuidString

        if cancelPrevious, let existing = tasks.removeValue(forKey: key) {
            existing.cancel()
        }

        let nextSequence = sequences[key, default: 0] &+ 1
        sequences[key] = nextSequence

        let task = Task { @MainActor [weak self] in
            let isCurrent: @MainActor () -> Bool = { [weak self] in
                guard !Task.isCancelled, let self else { return false }
                return self.sequences[key] == nextSequence
            }
            await operation(isCurrent)
            if let self, self.sequences[key] == nextSequence {
                self.tasks.removeValue(forKey: key)
            }
        }
        tasks[key] = task
    }

    func cancel(id: String) {
        sequences[id, default: 0] &+= 1
        if let existing = tasks.removeValue(forKey: id) {
            existing.cancel()
        }
    }

    func cancelAll() {
        for key in sequences.keys {
            sequences[key, default: 0] &+= 1
        }
        let running = tasks.values
        tasks.removeAll()
        for task in running {
            task.cancel()
        }
    }
}
