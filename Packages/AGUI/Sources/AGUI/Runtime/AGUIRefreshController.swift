import Foundation

/// Lifecycle-scoped controller that drives payload-declared `AGUIRefreshPolicy` loops.
/// Automatically pauses on `willDeactivate`, resumes on `willActivate`, evaluates `stopWhen`,
/// and respects server-controlled interval updates or `"refresh": null` stop directives.
final class AGUIRefreshController {
    private static let timerId = "__agui_refresh_policy__"
    static let defaultMinimumInterval: Double = 0.5

    private(set) var activePolicy: AGUIRefreshPolicy?
    private(set) var isRunning: Bool = false
    private var pausedPolicy: AGUIRefreshPolicy?
    private var storedContext: AGUIActionExecutionContext?
    private var task: Task<Void, Never>?

    deinit {
        task?.cancel()
    }

    func start(
        policy: AGUIRefreshPolicy,
        context: AGUIActionExecutionContext,
        minimumInterval: Double = defaultMinimumInterval,
        onTick: @escaping @MainActor (AGUIRefreshPolicy, AGUIActionExecutionContext) -> Void
    ) {
        stop()
        activePolicy = policy
        pausedPolicy = nil
        storedContext = context
        isRunning = true

        let interval = max(policy.interval, minimumInterval)
        let nanos = UInt64(interval * 1_000_000_000)

        task = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: nanos)
                } catch {
                    break
                }
                guard !Task.isCancelled, let self, self.isRunning, let currentPolicy = self.activePolicy else {
                    break
                }
                let tickContext = self.storedContext ?? context
                onTick(currentPolicy, tickContext)
            }
        }
    }

    func pause() {
        guard let policy = activePolicy else {
            task?.cancel()
            task = nil
            isRunning = false
            return
        }
        task?.cancel()
        task = nil
        isRunning = false
        if policy.onlyWhileActive ?? true {
            pausedPolicy = policy
        }
    }

    func resumeIfNeeded(
        context: AGUIActionExecutionContext,
        minimumInterval: Double = defaultMinimumInterval,
        onTick: @escaping @MainActor (AGUIRefreshPolicy, AGUIActionExecutionContext) -> Void
    ) {
        guard !isRunning, let policy = pausedPolicy else { return }
        start(policy: policy, context: context, minimumInterval: minimumInterval, onTick: onTick)
    }

    func stop() {
        task?.cancel()
        task = nil
        isRunning = false
        activePolicy = nil
        pausedPolicy = nil
        storedContext = nil
    }
}
