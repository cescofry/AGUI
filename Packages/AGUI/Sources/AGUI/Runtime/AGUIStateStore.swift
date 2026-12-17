import Foundation
import Observation
import SwiftUI

/// Live observable state container for a running AGUI document or screen.
@Observable
public final class AGUIStateStore {
    public static let maxBindingCascadeDepth = 16
    public static let maxActionMacroDepth = 8
    static let maxJavaScriptLogEntries = 100

    public internal(set) var values: [String: AGUIValue]
    public let appState: AGUIAppStateStore
    public private(set) var activationInput: [String: AGUIValue] = [:]
    public private(set) var isActive: Bool = false
    public private(set) var hasMounted: Bool = false
    public private(set) var bindings: [AGUIBinding]
    public internal(set) var slotOverrides: [String: AGUISlotUpdate] = [:]
    public internal(set) var javascriptLogs: [AGUIJavaScriptLogEntry] = []

    @ObservationIgnored public var onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)?
    @ObservationIgnored public var minimumRefreshInterval: Double = AGUIRefreshController.defaultMinimumInterval

    private let initialValues: [String: AGUIValue]
    @ObservationIgnored let jsEngine: AGUIJavaScriptEngine
    @ObservationIgnored private let timerScheduler = AGUITimerScheduler()
    @ObservationIgnored let requestScheduler = AGUIRequestScheduler()
    @ObservationIgnored let refreshController = AGUIRefreshController()
    @ObservationIgnored private var prefetchScheduler: AGUIPrefetchScheduler?
    @ObservationIgnored private var appStateObserverID: UUID?
    @ObservationIgnored weak var observedPermissionManager: AGUIPermissionManager?
    @ObservationIgnored var permissionObserverID: UUID?
    @ObservationIgnored var locationSubscriptionToken: UUID?
    @ObservationIgnored var locationTargetKey: String?
    @ObservationIgnored var activeContext: AGUIActionExecutionContext = AGUIActionExecutionContext()
    @ObservationIgnored var isEvaluatingBindings: Bool = false
    @ObservationIgnored var pendingChangedKeys: Set<String> = []

    public init(
        initialValues: [String: AGUIValue] = [:],
        bindings: [AGUIBinding] = [],
        appState: AGUIAppStateStore? = nil,
        onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)? = nil
    ) {
        self.values = initialValues
        self.initialValues = initialValues
        self.bindings = bindings
        let resolvedAppState = appState ?? AGUIAppStateStore()
        self.appState = resolvedAppState
        self.onJavaScriptLog = onJavaScriptLog
        self.jsEngine = AGUIJavaScriptEngine()
        self.jsEngine.logHandler = { [weak self] entry in
            self?.recordJavaScriptLog(entry)
        }
        self.appStateObserverID = resolvedAppState.addObserver { [weak self] changedKeys in
            guard let self else { return }
            let prefixed = Set(changedKeys.map { "$app.\($0)" })
            self.notifyStateChanged(prefixed)
        }
    }

    deinit {
        if let appStateObserverID {
            appState.removeObserver(appStateObserverID)
        }
        stopLocationUpdatesInternal()
        prefetchScheduler?.cancelAll()
        refreshController.stop()
        if let permissionObserverID {
            observedPermissionManager?.removeObserver(permissionObserverID)
        }
    }

    public var activeTimerIDs: Set<String> {
        timerScheduler.activeTimerIDs
    }

    public var activeRequestIDs: Set<String> {
        requestScheduler.activeRequestIDs
    }

    public var activePrefetchKeys: Set<String> {
        prefetchScheduler?.activePrefetchKeys ?? []
    }

    public var activeRefreshPolicy: AGUIRefreshPolicy? {
        refreshController.activePolicy
    }

    public var isRefreshingPolicyActive: Bool {
        refreshController.isRunning
    }

    public subscript(key: String) -> AGUIValue? {
        get {
            if key == "$app" {
                return .object(appState.values)
            }
            if let appKey = Self.appStateKey(from: key) {
                return appState[appKey]
            }
            return values[key]
        }
        set {
            if let appKey = Self.appStateKey(from: key) {
                appState[appKey] = newValue
                return
            }
            guard values[key] != newValue else { return }
            values[key] = newValue
            notifyStateChanged([key])
        }
    }

    public func set(_ key: String, to value: AGUIValue) {
        if let appKey = Self.appStateKey(from: key) {
            appState.set(appKey, to: value)
            return
        }
        guard values[key] != value else { return }
        values[key] = value
        notifyStateChanged([key])
    }

    /// Merges multiple state updates in one pass, skipping keys whose value did not change.
    public func merge(_ updates: [String: AGUIValue]) {
        var changed: Set<String> = []
        var appUpdates: [String: AGUIValue] = [:]
        for (key, value) in updates {
            if let appKey = Self.appStateKey(from: key) {
                appUpdates[appKey] = value
            } else if values[key] != value {
                values[key] = value
                changed.insert(key)
            }
        }
        if !appUpdates.isEmpty {
            appState.merge(appUpdates)
        }
        if !changed.isEmpty {
            notifyStateChanged(changed)
        }
    }

    /// Replaces the reactive bindings attached to this store.
    public func setBindings(_ newBindings: [AGUIBinding]) {
        self.bindings = newBindings
    }

    /// Looks up a value by exact top-level key or dot-separated path, checking `scope` first.
    public func value(forPath path: String, scope: AGUIEvaluationScope) -> AGUIValue? {
        if !scope.isEmpty, let scoped = scope.value(forPath: path) {
            return scoped
        }
        return value(forPath: path)
    }

    /// Looks up a value by exact top-level key or dot-separated path (e.g. `"submission.email"`, `"items.0.title"`, `"$app.savedHome.name"`).
    public func value(forPath path: String) -> AGUIValue? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if trimmed == "$app" {
            return .object(appState.values)
        }
        if let appPath = Self.appStateKey(from: trimmed) {
            return appState.value(forPath: appPath)
        }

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
        if let appKey = Self.appStateKey(from: key) {
            appState.increment(appKey, by: amount)
            return
        }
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
        if let appKey = Self.appStateKey(from: key) {
            appState.toggle(appKey)
            return
        }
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

        attachPermissionObserver(for: activationContext)
        syncLocationState(context: activationContext, notifyBindings: false)

        if !hasMounted {
            hasMounted = true
            if let mountActions = lifecycle?.onMount, !mountActions.isEmpty {
                let wasEvaluating = isEvaluatingBindings
                isEvaluatingBindings = true
                execute(mountActions, context: activationContext)
                pendingChangedKeys.removeAll()
                isEvaluatingBindings = wasEvaluating
            }
        }

        if let actions = lifecycle?.willActivate, !actions.isEmpty {
            let wasEvaluating = isEvaluatingBindings
            isEvaluatingBindings = true
            execute(actions, context: activationContext)
            pendingChangedKeys.removeAll()
            isEvaluatingBindings = wasEvaluating
        }

        evaluateAllBindings(context: activationContext)

        if refreshController.activePolicy != nil {
            resumeRefreshIfNeeded(context: activationContext)
        } else if let policy = activationContext.document?.refresh {
            startRefresh(policy: policy, context: activationContext)
        }
    }

    /// Deactivates the screen, runs `lifecycle.willDeactivate`, and cancels all active timers and network requests.
    public func deactivate(
        lifecycle: AGUILifecycle?,
        context: AGUIActionExecutionContext = AGUIActionExecutionContext()
    ) {
        guard isActive else {
            cancelAllTimers()
            cancelAllRequests()
            cancelAllPrefetches()
            refreshController.pause()
            return
        }
        isActive = false
        if let actions = lifecycle?.willDeactivate, !actions.isEmpty {
            var deactivationContext = context
            deactivationContext.activationInput = activationInput
            execute(actions, context: deactivationContext)
        }
        cancelAllTimers()
        cancelAllRequests()
        cancelAllPrefetches()
        refreshController.pause()
        stopLocationUpdatesInternal()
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
        guard !actions.isEmpty else {
            timerScheduler.cancel(id: id)
            return
        }
        timerScheduler.start(id: id, interval: interval, repeats: repeats) { [weak self] in
            self?.execute(actions, context: context)
        }
    }

    public func cancelTimer(id: String) {
        timerScheduler.cancel(id: id)
    }

    public func cancelAllTimers() {
        timerScheduler.cancelAll()
    }

    public func cancelRequest(id: String) {
        requestScheduler.cancel(id: id)
    }

    public func cancelAllRequests() {
        requestScheduler.cancelAll()
    }

    /// Schedules background pre-caching of external blocks after the screen is active.
    public func schedulePrefetch(
        _ blocks: [AGUIBlockReference],
        context: AGUIActionExecutionContext = AGUIActionExecutionContext(),
        delayNanoseconds: UInt64 = 0,
        onComplete: (@Sendable (AGUIBlockReference, Bool) -> Void)? = nil
    ) {
        guard !blocks.isEmpty else { return }
        let resolver = context.blockResolver ?? AGUIBlockResolver()
        let scheduler: AGUIPrefetchScheduler
        if let existing = prefetchScheduler, existing.resolver === resolver {
            scheduler = existing
        } else {
            let created = AGUIPrefetchScheduler(resolver: resolver)
            prefetchScheduler = created
            scheduler = created
        }
        scheduler.schedule(
            blocks,
            sourceURL: context.sourceURL,
            networkController: context.networkController ?? AGUINetworkController.shared,
            delayNanoseconds: delayNanoseconds,
            onComplete: onComplete
        )
    }

    /// Cancels all in-flight background prefetch tasks owned by this screen store.
    public func cancelAllPrefetches() {
        prefetchScheduler?.cancelAll()
    }

    /// Awaits completion of all currently scheduled background prefetch tasks (useful in unit tests).
    public func waitForPrefetches() async {
        await prefetchScheduler?.waitForAll()
    }

    /// Evaluates a simple state condition such as `"isExpanded"`, `"!isLocked"`, or `"form.isValid"`.
    public func evaluateCondition(_ expression: String, scope: AGUIEvaluationScope = .empty) -> Bool {
        let trimmed = expression.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        if trimmed.hasPrefix("!") {
            let key = String(trimmed.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
            return !(value(forPath: key, scope: scope)?.isTruthy ?? false)
        }
        return value(forPath: trimmed, scope: scope)?.isTruthy ?? false
    }

    /// Resolves `{{stateKey}}` and `{{nested.path}}` placeholders against `scope` and the live state store.
    /// Unknown keys are preserved verbatim to make template typos visible.
    public func interpolate(_ template: String, scope: AGUIEvaluationScope = .empty) -> String {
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

            if let value = value(forPath: key, scope: scope) {
                result.append(value.displayString)
            } else {
                result.append(contentsOf: template[openRange.lowerBound..<closeRange.upperBound])
            }

            cursor = closeRange.upperBound
        }

        return result
    }


    static func appStateKey(from key: String) -> String? {
        guard key.hasPrefix("$app.") else { return nil }
        let stripped = String(key.dropFirst(5))
        return stripped.isEmpty ? nil : stripped
    }
}
