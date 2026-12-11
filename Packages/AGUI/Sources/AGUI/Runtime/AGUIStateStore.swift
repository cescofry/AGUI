import Foundation
import Observation

/// Live observable state container for a running AGUI document or screen.
@Observable
public final class AGUIStateStore {
    public static let maxBindingCascadeDepth = 16
    private static let maxJavaScriptLogEntries = 100

    public private(set) var values: [String: AGUIValue]
    public private(set) var activationInput: [String: AGUIValue] = [:]
    public private(set) var isActive: Bool = false
    public private(set) var bindings: [AGUIBinding]
    public private(set) var javascriptLogs: [AGUIJavaScriptLogEntry] = []

    @ObservationIgnored public var onJavaScriptLog: (@Sendable (AGUIJavaScriptLogEntry) -> Void)?

    private let initialValues: [String: AGUIValue]
    @ObservationIgnored private let jsEngine: AGUIJavaScriptEngine
    @ObservationIgnored private var activeContext: AGUIActionExecutionContext = AGUIActionExecutionContext()
    @ObservationIgnored private var timerTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var isEvaluatingBindings: Bool = false
    @ObservationIgnored private var pendingChangedKeys: Set<String> = []

    public init(
        initialValues: [String: AGUIValue] = [:],
        bindings: [AGUIBinding] = [],
        onJavaScriptLog: (@Sendable (AGUIJavaScriptLogEntry) -> Void)? = nil
    ) {
        self.values = initialValues
        self.initialValues = initialValues
        self.bindings = bindings
        self.onJavaScriptLog = onJavaScriptLog
        self.jsEngine = AGUIJavaScriptEngine()
        self.jsEngine.logHandler = { [weak self] entry in
            self?.recordJavaScriptLog(entry)
        }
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
        set {
            guard values[key] != newValue else { return }
            values[key] = newValue
            notifyStateChanged([key])
        }
    }

    public func set(_ key: String, to value: AGUIValue) {
        guard values[key] != value else { return }
        values[key] = value
        notifyStateChanged([key])
    }

    /// Merges multiple state updates in one pass, skipping keys whose value did not change.
    public func merge(_ updates: [String: AGUIValue]) {
        var changed: Set<String> = []
        for (key, value) in updates {
            if values[key] != value {
                values[key] = value
                changed.insert(key)
            }
        }
        if !changed.isEmpty {
            notifyStateChanged(changed)
        }
    }

    /// Replaces the reactive bindings attached to this store.
    public func setBindings(_ newBindings: [AGUIBinding]) {
        self.bindings = newBindings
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
        let newValue: AGUIValue
        switch (values[key], delta) {
        case (.int(let current), .int(let step)):
            newValue = .int(current + step)
        case (.none, .int(let step)), (.null, .int(let step)):
            newValue = .int(step)
        case (let current, let step):
            let currentDouble = current?.doubleValue ?? 0
            let stepDouble = step.doubleValue ?? 1
            newValue = .double(currentDouble + stepDouble)
        }
        guard values[key] != newValue else { return }
        values[key] = newValue
        notifyStateChanged([key])
    }

    public func toggle(_ key: String) {
        let current = values[key]?.boolValue ?? false
        let newValue = AGUIValue.bool(!current)
        guard values[key] != newValue else { return }
        values[key] = newValue
        notifyStateChanged([key])
    }

    public func reset() {
        values = initialValues
        if !activationInput.isEmpty {
            values["$input"] = .object(activationInput)
        } else if values["$input"] != nil {
            values["$input"] = .object([:])
        }
        evaluateAllBindings(context: activeContext)
    }

    /// Activates the screen with optional navigation input, runs `lifecycle.willActivate`,
    /// and then evaluates all reactive bindings once to compute initial derived state.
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

        var activationContext = context
        activationContext.activationInput = activationInput
        activeContext = activationContext

        if let actions = lifecycle?.willActivate, !actions.isEmpty {
            let wasEvaluating = isEvaluatingBindings
            isEvaluatingBindings = true
            execute(actions, context: activationContext)
            pendingChangedKeys.removeAll()
            isEvaluatingBindings = wasEvaluating
        }

        evaluateAllBindings(context: activationContext)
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

    /// Evaluates every reactive binding once in declaration order (with cascade & cycle protection).
    public func evaluateAllBindings(context: AGUIActionExecutionContext? = nil) {
        guard !bindings.isEmpty else { return }
        let executionContext = context ?? activeContext
        runReactiveBindings(changedKeys: [], initialEvaluation: true, context: executionContext)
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
        if context.document != nil || context.navigation != nil || context.registry != nil || context.sourceURL != nil {
            activeContext = context
        }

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

        case .javascript(let id, let inputKeys, let script, let output):
            executeJavaScriptAction(
                id: id,
                inputKeys: inputKeys,
                script: script,
                output: output,
                context: context
            )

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

    // MARK: - Reactive JavaScript Binding Runtime

    private func recordJavaScriptLog(_ entry: AGUIJavaScriptLogEntry) {
        javascriptLogs.insert(entry, at: 0)
        if javascriptLogs.count > Self.maxJavaScriptLogEntries {
            javascriptLogs.removeLast(javascriptLogs.count - Self.maxJavaScriptLogEntries)
        }
        onJavaScriptLog?(entry)
    }

    private func stateSnapshotExcludingInternal() -> [String: AGUIValue] {
        var snapshot: [String: AGUIValue] = [:]
        snapshot.reserveCapacity(values.count)
        for (key, value) in values where key != "$input" {
            snapshot[key] = value
        }
        return snapshot
    }

    private func resolvedInputs(for keys: [String]) -> [String: AGUIValue] {
        var resolved: [String: AGUIValue] = [:]
        resolved.reserveCapacity(keys.count)
        for key in keys {
            resolved[key] = value(forPath: key) ?? .null
        }
        return resolved
    }

    private func executeJavaScriptAction(
        id: String?,
        inputKeys: [String]?,
        script: String,
        output: String?,
        context: AGUIActionExecutionContext
    ) {
        let stateSnapshot = stateSnapshotExcludingInternal()
        let inputsDict = inputKeys.map { resolvedInputs(for: $0) } ?? stateSnapshot
        let resolvedActivation = context.activationInput.isEmpty ? activationInput : context.activationInput

        let result = jsEngine.evaluate(
            bindingId: id ?? "js-action",
            script: script,
            inputs: inputsDict,
            state: stateSnapshot,
            activationInput: resolvedActivation,
            outputKey: output
        )

        if !result.stateUpdates.isEmpty {
            merge(result.stateUpdates)
        }
        if !result.actions.isEmpty {
            execute(result.actions, context: context)
        }
    }

    private func notifyStateChanged(_ changedKeys: Set<String>) {
        guard !changedKeys.isEmpty, !bindings.isEmpty else { return }
        if isEvaluatingBindings {
            pendingChangedKeys.formUnion(changedKeys)
            return
        }
        runReactiveBindings(changedKeys: changedKeys, initialEvaluation: false, context: activeContext)
    }

    private func runReactiveBindings(
        changedKeys: Set<String>,
        initialEvaluation: Bool,
        context: AGUIActionExecutionContext
    ) {
        guard !bindings.isEmpty else { return }
        if isEvaluatingBindings {
            pendingChangedKeys.formUnion(changedKeys)
            return
        }

        isEvaluatingBindings = true
        defer {
            isEvaluatingBindings = false
            pendingChangedKeys.removeAll()
        }

        var currentChanged = changedKeys
        var pass = 0

        while pass < Self.maxBindingCascadeDepth {
            let matchingBindings = bindings.enumerated().compactMap { index, binding -> (String, [String], String, String?)? in
                guard case .javascript(let id, let inputs, let script, let output) = binding else {
                    return nil
                }
                if initialEvaluation && pass == 0 {
                    return (id ?? "binding-\(index)", inputs, script, output)
                }
                if Self.inputsMatch(inputs, changedKeys: currentChanged) {
                    return (id ?? "binding-\(index)", inputs, script, output)
                }
                return nil
            }

            if matchingBindings.isEmpty {
                break
            }

            var nextChanged: Set<String> = []
            var queuedActions: [AGUIAction] = []

            for (bindingId, inputKeys, script, outputKey) in matchingBindings {
                let stateSnapshot = stateSnapshotExcludingInternal()
                let inputsDict = resolvedInputs(for: inputKeys)
                let resolvedActivation = context.activationInput.isEmpty ? activationInput : context.activationInput

                let result = jsEngine.evaluate(
                    bindingId: bindingId,
                    script: script,
                    inputs: inputsDict,
                    state: stateSnapshot,
                    activationInput: resolvedActivation,
                    outputKey: outputKey
                )

                for (key, value) in result.stateUpdates {
                    if values[key] != value {
                        values[key] = value
                        nextChanged.insert(key)
                    }
                }
                if !result.actions.isEmpty {
                    queuedActions.append(contentsOf: result.actions)
                }
            }

            if !queuedActions.isEmpty {
                execute(queuedActions, context: context)
            }

            if !pendingChangedKeys.isEmpty {
                nextChanged.formUnion(pendingChangedKeys)
                pendingChangedKeys.removeAll()
            }

            if nextChanged.isEmpty {
                break
            }

            currentChanged = nextChanged
            pass += 1
        }

        if pass >= Self.maxBindingCascadeDepth && !currentChanged.isEmpty {
            recordJavaScriptLog(AGUIJavaScriptLogEntry(
                bindingId: "reactive-runtime",
                level: .warn,
                message: "Stopped reactive JavaScript binding cascade after \(Self.maxBindingCascadeDepth) passes to prevent a cycle."
            ))
        }
    }

    private static func inputsMatch(_ inputs: [String], changedKeys: Set<String>) -> Bool {
        for input in inputs {
            if changedKeys.contains(input) {
                return true
            }
            if let rootKey = input.split(separator: ".").first,
               changedKeys.contains(String(rootKey)) {
                return true
            }
        }
        return false
    }
}
