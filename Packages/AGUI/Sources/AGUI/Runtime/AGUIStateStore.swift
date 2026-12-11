import Foundation
import Observation

/// Live observable state container for a running AGUI document or screen.
@Observable
public final class AGUIStateStore {
    public private(set) var values: [String: AGUIValue]
    public private(set) var activationInput: [String: AGUIValue] = [:]
    public private(set) var isActive: Bool = false

    private let initialValues: [String: AGUIValue]
    @ObservationIgnored private var timerTasks: [String: Task<Void, Never>] = [:]

    public init(initialValues: [String: AGUIValue] = [:]) {
        self.values = initialValues
        self.initialValues = initialValues
    }

    deinit {
        for task in timerTasks.values {
            task.cancel()
        }
    }

    public var activeTimerIDs: Set<String> {
        Set(timerTasks.keys)
    }

    public subscript(key: String) -> AGUIValue? {
        get { values[key] }
        set { values[key] = newValue }
    }

    public func set(_ key: String, to value: AGUIValue) {
        guard values[key] != value else { return }
        values[key] = value
    }

    /// Merges multiple state updates in one pass, skipping keys whose value did not change.
    public func merge(_ updates: [String: AGUIValue]) {
        for (key, value) in updates {
            if values[key] != value {
                values[key] = value
            }
        }
    }

    /// Looks up a value by exact top-level key or dot-separated path (e.g. `"submission.email"`, `"items.0.title"`).
    public func value(forPath path: String) -> AGUIValue? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let direct = values[trimmed] {
            return direct
        }

        let segments = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard let rootSegment = segments.first else { return nil }
        guard let rootValue = values[String(rootSegment)] else { return nil }

        let remainder = segments.dropFirst()
        if remainder.isEmpty {
            return rootValue
        }
        return rootValue.value(atPathComponents: remainder)
    }

    public func increment(_ key: String, by amount: AGUIValue? = nil) {
        let delta = amount ?? .int(1)
        switch (values[key], delta) {
        case (.int(let current), .int(let step)):
            values[key] = .int(current + step)
        case (.none, .int(let step)), (.null, .int(let step)):
            values[key] = .int(step)
        case (let current, let step):
            let currentDouble = current?.doubleValue ?? 0
            let stepDouble = step.doubleValue ?? 1
            values[key] = .double(currentDouble + stepDouble)
        }
    }

    public func toggle(_ key: String) {
        let current = values[key]?.boolValue ?? false
        values[key] = .bool(!current)
    }

    public func reset() {
        values = initialValues
        if !activationInput.isEmpty {
            values["$input"] = .object(activationInput)
        }
    }

    /// Activates the screen with optional navigation input and runs `lifecycle.willActivate`.
    public func activate(
        input: [String: AGUIValue] = [:],
        lifecycle: AGUILifecycle?,
        context: AGUIActionExecutionContext = AGUIActionExecutionContext()
    ) {
        isActive = true
        if !input.isEmpty {
            activationInput = input
            values["$input"] = .object(input)
        } else if values["$input"] == nil {
            values["$input"] = .object([:])
        }

        guard let actions = lifecycle?.willActivate, !actions.isEmpty else { return }
        var activationContext = context
        activationContext.activationInput = activationInput
        execute(actions, context: activationContext)
    }

    /// Deactivates the screen, runs `lifecycle.willDeactivate`, and cancels all active timers.
    public func deactivate(
        lifecycle: AGUILifecycle?,
        context: AGUIActionExecutionContext = AGUIActionExecutionContext()
    ) {
        guard isActive else {
            cancelAllTimers()
            return
        }
        isActive = false
        if let actions = lifecycle?.willDeactivate, !actions.isEmpty {
            var deactivationContext = context
            deactivationContext.activationInput = activationInput
            execute(actions, context: deactivationContext)
        }
        cancelAllTimers()
    }

    /// Starts (or replaces) a named timer that executes `actions` after `interval` seconds.
    /// Timers are automatically cancelled when the screen deactivates or the store is deallocated.
    public func startTimer(
        id: String,
        interval: Double,
        repeats: Bool,
        actions: [AGUIAction],
        context: AGUIActionExecutionContext = AGUIActionExecutionContext()
    ) {
        cancelTimer(id: id)
        guard !actions.isEmpty else { return }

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
                    self.timerTasks.removeValue(forKey: id)
                }
                self.execute(actions, context: context)
                if !repeats {
                    break
                }
            }
        }
        timerTasks[id] = task
    }

    public func cancelTimer(id: String) {
        if let existing = timerTasks.removeValue(forKey: id) {
            existing.cancel()
        }
    }

    public func cancelAllTimers() {
        let tasks = timerTasks.values
        timerTasks.removeAll()
        for task in tasks {
            task.cancel()
        }
    }

    /// Evaluates a simple state condition such as `"isExpanded"`, `"!isLocked"`, or `"form.isValid"`.
    public func evaluateCondition(_ expression: String) -> Bool {
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        if trimmed.hasPrefix("!") {
            let key = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
            return !(value(forPath: key)?.isTruthy ?? false)
        }
        return value(forPath: trimmed)?.isTruthy ?? false
    }

    /// Resolves `{{stateKey}}` and `{{nested.path}}` placeholders against the live state store.
    /// Unknown keys are preserved verbatim to make template typos visible.
    public func interpolate(_ template: String) -> String {
        guard template.contains("{{") else { return template }

        var result = ""
        var cursor = template.startIndex

        while cursor < template.endIndex {
            guard let openRange = template.range(of: "{{", range: cursor..<template.endIndex),
                  let closeRange = template.range(of: "}}", range: openRange.upperBound..<template.endIndex)
            else {
                result.append(contentsOf: template[cursor..<template.endIndex])
                break
            }

            result.append(contentsOf: template[cursor..<openRange.lowerBound])
            let rawKey = template[openRange.upperBound..<closeRange.lowerBound]
            let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)

            if let value = value(forPath: key) {
                result.append(value.displayString)
            } else {
                result.append(contentsOf: template[openRange.lowerBound..<closeRange.upperBound])
            }

            cursor = closeRange.upperBound
        }

        return result
    }

    /// Executes a single action against this state store and optional custom action registry.
    public func execute(_ action: AGUIAction, registry: AGUIActionRegistry? = nil) {
        execute(action, context: AGUIActionExecutionContext(registry: registry))
    }

    /// Executes an ordered list of actions against this state store and optional custom action registry.
    public func execute(_ actions: [AGUIAction], registry: AGUIActionRegistry? = nil) {
        execute(actions, context: AGUIActionExecutionContext(registry: registry))
    }

    /// Executes a single action with full document, navigation, and registry context.
    public func execute(_ action: AGUIAction, context: AGUIActionExecutionContext) {
        switch action {
        case .setState(let key, let value):
            set(key, to: value)

        case .increment(let key, let amount):
            increment(key, by: amount)

        case .toggle(let key):
            toggle(key)

        case .resetState:
            reset()

        case .sequence(let actions):
            execute(actions, context: context)

        case .navigate(let presentation, let destination, let data):
            context.navigation?.navigate(
                presentation: presentation,
                destination: destination,
                data: data,
                fromDocument: context.document,
                store: self,
                sourceURL: context.sourceURL
            )

        case .pop:
            context.navigation?.pop()

        case .dismiss:
            context.navigation?.dismiss()

        case .popToRoot:
            context.navigation?.popToRoot()

        case .startTimer(let id, let interval, let repeats, let actions):
            startTimer(
                id: id,
                interval: interval,
                repeats: repeats,
                actions: actions,
                context: context
            )

        case .cancelTimer(let id):
            cancelTimer(id: id)

        case .custom(let name, let payload):
            let actionContext = AGUIActionContext(
                actionName: name,
                payload: payload ?? [:],
                state: self
            )
            context.registry?.dispatch(actionContext)

        case .unknown:
            break
        }
    }

    /// Executes an ordered list of actions with full document, navigation, and registry context.
    public func execute(_ actions: [AGUIAction], context: AGUIActionExecutionContext) {
        for action in actions {
            execute(action, context: context)
        }
    }
}
