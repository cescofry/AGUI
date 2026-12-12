import Foundation
import Observation
import SwiftUI

/// Live observable state container for a running AGUI document or screen.
@Observable
public final class AGUIStateStore {
    public static let maxBindingCascadeDepth = 16
    private static let maxJavaScriptLogEntries = 100

    public private(set) var values: [String: AGUIValue]
    public let appState: AGUIAppStateStore
    public private(set) var activationInput: [String: AGUIValue] = [:]
    public private(set) var isActive: Bool = false
    public private(set) var bindings: [AGUIBinding]
    public private(set) var javascriptLogs: [AGUIJavaScriptLogEntry] = []

    @ObservationIgnored public var onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)?

    private let initialValues: [String: AGUIValue]
    @ObservationIgnored private let jsEngine: AGUIJavaScriptEngine
    @ObservationIgnored private let timerScheduler = AGUITimerScheduler()
    @ObservationIgnored private let requestScheduler = AGUIRequestScheduler()
    @ObservationIgnored private var appStateObserverID: UUID?
    @ObservationIgnored private weak var observedPermissionManager: AGUIPermissionManager?
    @ObservationIgnored private var permissionObserverID: UUID?
    @ObservationIgnored private var locationSubscriptionToken: UUID?
    @ObservationIgnored private var locationTargetKey: String?
    @ObservationIgnored private var activeContext: AGUIActionExecutionContext = AGUIActionExecutionContext()
    @ObservationIgnored private var isEvaluatingBindings: Bool = false
    @ObservationIgnored private var pendingChangedKeys: Set<String> = []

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

        if let actions = lifecycle?.willActivate, !actions.isEmpty {
            let wasEvaluating = isEvaluatingBindings
            isEvaluatingBindings = true
            execute(actions, context: activationContext)
            pendingChangedKeys.removeAll()
            isEvaluatingBindings = wasEvaluating
        }

        evaluateAllBindings(context: activationContext)
    }

    /// Deactivates the screen, runs `lifecycle.willDeactivate`, and cancels all active timers and network requests.
    public func deactivate(
        lifecycle: AGUILifecycle?,
        context: AGUIActionExecutionContext = AGUIActionExecutionContext()
    ) {
        guard isActive else {
            cancelAllTimers()
            cancelAllRequests()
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

    /// Executes a single action against this state store and optional custom action registry.
    public func execute(_ action: AGUIAction, registry: AGUIActionRegistry? = nil) {
        execute(action, context: AGUIActionExecutionContext(registry: registry))
    }

    /// Executes an ordered list of actions against this state store and optional custom action registry.
    public func execute(_ actions: [AGUIAction], registry: AGUIActionRegistry? = nil) {
        execute(actions, context: AGUIActionExecutionContext(registry: registry))
    }

    /// Executes a single action with full document, navigation, network, and registry context.
    public func execute(_ action: AGUIAction, context: AGUIActionExecutionContext) {
        if context.document != nil || context.navigation != nil || context.registry != nil || context.sourceURL != nil || context.networkController != nil || context.permissionManager != nil {
            activeContext = context
            attachPermissionObserver(for: context)
        }

        switch action {
        case .setState(let key, let value):
            set(key, to: value)

        case .setAppState(let key, let value):
            appState.set(key, to: value)

        case .removeAppState(let key):
            appState.remove(key)

        case .increment(let key, let amount):
            increment(key, by: amount)

        case .toggle(let key):
            toggle(key)

        case .resetState:
            reset()

        case .sequence(let actions):
            execute(actions, context: context)

        case .animate(let animation, let actions):
            withAnimation(animation.swiftUIAnimation) {
                execute(actions, context: context)
            }

        case .navigate(let presentation, let destination, let data):
            context.navigation?.navigate(
                presentation: presentation,
                destination: destination,
                data: data,
                fromDocument: context.document,
                store: self,
                sourceURL: context.sourceURL,
                scope: context.scope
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

        case .httpRequest(
            let id,
            let rawURL,
            let method,
            let headers,
            let data,
            let encoding,
            let responseKey,
            let statusCodeKey,
            let loadingKey,
            let errorKey,
            let cancelPrevious,
            let onSuccess,
            let onError
        ):
            executeHTTPRequest(
                id: id,
                rawURL: rawURL,
                method: method,
                headers: headers,
                data: data,
                encoding: encoding,
                responseKey: responseKey,
                statusCodeKey: statusCodeKey,
                loadingKey: loadingKey,
                errorKey: errorKey,
                cancelPrevious: cancelPrevious,
                onSuccess: onSuccess,
                onError: onError,
                context: context
            )

        case .cancelRequest(let id):
            cancelRequest(id: id)

        case .requestPermission(let permission, let statusKey, let onGranted, let onDenied):
            executeRequestPermission(
                permission: permission,
                statusKey: statusKey,
                onGranted: onGranted,
                onDenied: onDenied,
                context: context
            )

        case .startLocationUpdates(let targetKey):
            executeStartLocationUpdates(targetKey: targetKey, context: context)

        case .stopLocationUpdates:
            stopLocationUpdatesInternal()

        case .fetchCurrentLocation(let targetKey, let onSuccess, let onError):
            executeFetchCurrentLocation(
                targetKey: targetKey,
                onSuccess: onSuccess,
                onError: onError,
                context: context
            )

        case .javascript(let id, let inputKeys, let script, let output):
            executeJavaScriptAction(
                id: id,
                inputKeys: inputKeys,
                script: script,
                output: output,
                context: context
            )

        case .custom(let name, let payload):
            let resolvedActivation = context.activationInput.isEmpty ? activationInput : context.activationInput
            let actionContext = AGUIActionContext(
                actionName: name,
                payload: payload ?? [:],
                state: self,
                navigation: context.navigation,
                sourceURL: context.sourceURL,
                activationInput: resolvedActivation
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
    // TODO: Extract reactive binding orchestration into a dedicated `AGUIBindingCoordinator`
    // once native composable state/validation binders are designed so both JS and native binders share one pipeline.

    private func recordJavaScriptLog(_ entry: AGUIJavaScriptLogEntry) {
        javascriptLogs.insert(entry, at: 0)
        if javascriptLogs.count > Self.maxJavaScriptLogEntries {
            javascriptLogs.removeLast(javascriptLogs.count - Self.maxJavaScriptLogEntries)
        }
        onJavaScriptLog?(entry)
    }

    private func stateSnapshotExcludingInternal() -> [String: AGUIValue] {
        var snapshot: [String: AGUIValue] = [:]
        snapshot.reserveCapacity(values.count + (appState.values.isEmpty ? 0 : 1))
        for (key, value) in values where key != "$input" && key != "$app" {
            snapshot[key] = value
        }
        if !appState.values.isEmpty {
            snapshot["$app"] = .object(appState.values)
        }
        return snapshot
    }

    private func resolvedInputs(for keys: [String], scope: AGUIEvaluationScope = .empty) -> [String: AGUIValue] {
        var resolved: [String: AGUIValue] = [:]
        resolved.reserveCapacity(keys.count)
        for key in keys {
            resolved[key] = value(forPath: key, scope: scope) ?? .null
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
        var stateSnapshot = stateSnapshotExcludingInternal()
        if !context.scope.isEmpty {
            for (k, v) in context.scope.values {
                stateSnapshot[k] = v
            }
        }
        let inputsDict = inputKeys.map { resolvedInputs(for: $0, scope: context.scope) } ?? stateSnapshot
        let resolvedActivation = context.activationInput.isEmpty ? activationInput : context.activationInput

        let result = jsEngine.evaluate(
            bindingId: id ?? "js-action",
            script: script,
            inputs: inputsDict,
            state: stateSnapshot,
            activationInput: resolvedActivation,
            outputKey: output
        )

        if !result.appStateUpdates.isEmpty {
            appState.merge(result.appStateUpdates)
        }
        if !result.stateUpdates.isEmpty {
            merge(result.stateUpdates)
        }
        if !result.actions.isEmpty {
            execute(result.actions, context: context)
        }
    }

    private func executeHTTPRequest(
        id: String?,
        rawURL: String,
        method: AGUIHTTPMethod?,
        headers: [String: String]?,
        data: AGUINavigationData?,
        encoding: AGUIParameterEncoding?,
        responseKey: String?,
        statusCodeKey: String?,
        loadingKey: String?,
        errorKey: String?,
        cancelPrevious: Bool?,
        onSuccess: [AGUIAction]?,
        onError: [AGUIAction]?,
        context: AGUIActionExecutionContext
    ) {
        let interpolatedURL = interpolate(rawURL, scope: context.scope).trimmingCharacters(in: .whitespacesAndNewlines)
        var resolvedHeaders: [String: String] = [:]
        if let headers {
            for (key, value) in headers {
                resolvedHeaders[key] = interpolate(value, scope: context.scope)
            }
        }
        let resolvedParams = data?.resolve(from: self, scope: context.scope) ?? [:]
        let request = AGUINetworkRequest(
            url: interpolatedURL,
            baseURL: context.sourceURL,
            method: method ?? .get,
            headers: resolvedHeaders,
            parameters: resolvedParams,
            encoding: encoding ?? .automatic
        )

        let controller = context.networkController ?? AGUINetworkController.shared
        let shouldCancelPrevious = cancelPrevious ?? (id != nil)

        var startUpdates: [String: AGUIValue] = [:]
        if let loadingKey, !loadingKey.isEmpty {
            startUpdates[loadingKey] = .bool(true)
        }
        if let errorKey, !errorKey.isEmpty {
            startUpdates[errorKey] = .string("")
        }
        if !startUpdates.isEmpty {
            merge(startUpdates)
        }

        requestScheduler.run(id: id, cancelPrevious: shouldCancelPrevious) { [weak self] isCurrent in
            guard let self else { return }
            do {
                let response = try await controller.send(request)
                guard isCurrent() else { return }

                let decodedValue = Self.decodeResponseValue(from: response.data)
                var updates: [String: AGUIValue] = [:]
                if let responseKey, !responseKey.isEmpty {
                    updates[responseKey] = decodedValue
                }
                if let statusCodeKey, !statusCodeKey.isEmpty {
                    updates[statusCodeKey] = .int(response.statusCode)
                }
                if let loadingKey, !loadingKey.isEmpty {
                    updates[loadingKey] = .bool(false)
                }
                if let errorKey, !errorKey.isEmpty {
                    updates[errorKey] = .string("")
                }
                if !updates.isEmpty {
                    self.merge(updates)
                }
                if let onSuccess, !onSuccess.isEmpty {
                    self.execute(onSuccess, context: context)
                }
            } catch is CancellationError {
                if isCurrent(), let loadingKey, !loadingKey.isEmpty {
                    self.set(loadingKey, to: .bool(false))
                }
            } catch {
                guard isCurrent() else { return }
                var updates: [String: AGUIValue] = [:]
                if let loadingKey, !loadingKey.isEmpty {
                    updates[loadingKey] = .bool(false)
                }
                if let errorKey, !errorKey.isEmpty {
                    updates[errorKey] = .string(error.localizedDescription)
                }
                if let statusCodeKey, !statusCodeKey.isEmpty,
                   case let AGUINetworkError.httpError(code, _) = error {
                    updates[statusCodeKey] = .int(code)
                }
                if !updates.isEmpty {
                    self.merge(updates)
                }
                if let onError, !onError.isEmpty {
                    self.execute(onError, context: context)
                }
            }
        }
    }

    private static func decodeResponseValue(from data: Data) -> AGUIValue {
        guard !data.isEmpty else { return .null }
        if let decoded = try? JSONDecoder().decode(AGUIValue.self, from: data) {
            return decoded
        }
        if let text = String(data: data, encoding: .utf8) {
            return .string(text)
        }
        return .null
    }

    // MARK: - Per-Mini-App Permissions & Location

    private func attachPermissionObserver(for context: AGUIActionExecutionContext) {
        let manager = context.permissionManager ?? observedPermissionManager
        guard let manager else { return }
        if observedPermissionManager === manager, permissionObserverID != nil {
            return
        }
        if let existingID = permissionObserverID {
            observedPermissionManager?.removeObserver(existingID)
        }
        observedPermissionManager = manager
        permissionObserverID = manager.addObserver { [weak self] in
            guard let self else { return }
            self.syncLocationState(context: self.activeContext, notifyBindings: true)
        }
    }

    private func syncLocationState(context: AGUIActionExecutionContext, notifyBindings: Bool) {
        guard let manager = context.permissionManager ?? observedPermissionManager,
              let document = context.document else {
            return
        }
        let nextLocation = manager.locationStateValue(
            appId: document.id,
            declaredPermissions: document.permissions
        )
        var changed: Set<String> = []
        if values["$location"] != nextLocation {
            values["$location"] = nextLocation
            changed.insert("$location")
        }
        if let targetKey = locationTargetKey, !targetKey.isEmpty {
            if nextLocation.value(atPath: "authorized")?.boolValue == true,
               nextLocation.value(atPath: "latitude")?.doubleValue != nil {
                if Self.appStateKey(from: targetKey) != nil {
                    set(targetKey, to: nextLocation)
                } else if values[targetKey] != nextLocation {
                    values[targetKey] = nextLocation
                    changed.insert(targetKey)
                }
            }
        }
        if notifyBindings && !changed.isEmpty {
            notifyStateChanged(changed)
        }
    }

    private func executeRequestPermission(
        permission: AGUIPermissionType,
        statusKey: String?,
        onGranted: [AGUIAction]?,
        onDenied: [AGUIAction]?,
        context: AGUIActionExecutionContext
    ) {
        let manager = context.permissionManager ?? observedPermissionManager ?? AGUIPermissionManager.shared
        attachPermissionObserver(for: AGUIActionExecutionContext(
            document: context.document,
            sourceURL: context.sourceURL,
            registry: context.registry,
            navigation: context.navigation,
            networkController: context.networkController,
            permissionManager: manager,
            activationInput: context.activationInput,
            scope: context.scope
        ))

        guard let document = context.document else {
            if let statusKey, !statusKey.isEmpty {
                set(statusKey, to: .string(AGUIPermissionStatus.denied.rawValue))
            }
            if let onDenied, !onDenied.isEmpty {
                execute(onDenied, context: context)
            }
            return
        }

        manager.requestPermission(
            permission,
            appId: document.id,
            appTitle: document.title,
            declaredPermissions: document.permissions
        ) { [weak self] status in
            guard let self else { return }
            self.syncLocationState(context: context, notifyBindings: true)
            if let statusKey, !statusKey.isEmpty {
                self.set(statusKey, to: .string(status.rawValue))
            }
            if status == .authorized {
                if let onGranted, !onGranted.isEmpty {
                    self.execute(onGranted, context: context)
                }
            } else {
                if let onDenied, !onDenied.isEmpty {
                    self.execute(onDenied, context: context)
                }
            }
        }
    }

    private func executeStartLocationUpdates(targetKey: String?, context: AGUIActionExecutionContext) {
        guard let document = context.document else { return }
        let manager = context.permissionManager ?? observedPermissionManager ?? AGUIPermissionManager.shared
        stopLocationUpdatesInternal()
        locationTargetKey = targetKey
        attachPermissionObserver(for: AGUIActionExecutionContext(
            document: document,
            sourceURL: context.sourceURL,
            registry: context.registry,
            navigation: context.navigation,
            networkController: context.networkController,
            permissionManager: manager,
            activationInput: context.activationInput,
            scope: context.scope
        ))
        locationSubscriptionToken = manager.subscribeLocationUpdates(
            appId: document.id,
            declaredPermissions: document.permissions
        )
        syncLocationState(context: context, notifyBindings: true)
    }

    private func executeFetchCurrentLocation(
        targetKey: String?,
        onSuccess: [AGUIAction]?,
        onError: [AGUIAction]?,
        context: AGUIActionExecutionContext
    ) {
        guard let document = context.document else {
            if let onError, !onError.isEmpty {
                execute(onError, context: context)
            }
            return
        }
        let manager = context.permissionManager ?? observedPermissionManager ?? AGUIPermissionManager.shared
        manager.fetchCurrentLocation(
            appId: document.id,
            declaredPermissions: document.permissions,
            onSuccess: { [weak self] sample in
                guard let self else { return }
                self.syncLocationState(context: context, notifyBindings: true)
                if let targetKey, !targetKey.isEmpty {
                    self.set(targetKey, to: .object(sample.aguiObject))
                }
                if let onSuccess, !onSuccess.isEmpty {
                    self.execute(onSuccess, context: context)
                }
            },
            onError: { [weak self] _ in
                guard let self else { return }
                self.syncLocationState(context: context, notifyBindings: true)
                if let onError, !onError.isEmpty {
                    self.execute(onError, context: context)
                }
            }
        )
    }

    private func stopLocationUpdatesInternal() {
        if let token = locationSubscriptionToken {
            observedPermissionManager?.unsubscribeLocationUpdates(token: token)
            locationSubscriptionToken = nil
        }
        locationTargetKey = nil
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

                var appUpdates = result.appStateUpdates
                for (key, value) in result.stateUpdates {
                    if let appKey = Self.appStateKey(from: key) {
                        appUpdates[appKey] = value
                    } else if values[key] != value {
                        values[key] = value
                        nextChanged.insert(key)
                    }
                }
                if !appUpdates.isEmpty {
                    appState.merge(appUpdates)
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

    private static func appStateKey(from key: String) -> String? {
        guard key.hasPrefix("$app.") else { return nil }
        let stripped = String(key.dropFirst(5))
        return stripped.isEmpty ? nil : stripped
    }

    private static func inputsMatch(_ inputs: [String], changedKeys: Set<String>) -> Bool {
        for input in inputs {
            if changedKeys.contains(input) {
                return true
            }
            if input == "$app" {
                if changedKeys.contains(where: { $0.hasPrefix("$app.") }) {
                    return true
                }
                continue
            }
            for changed in changedKeys {
                if input.hasPrefix(changed + ".") {
                    return true
                }
            }
        }
        return false
    }
}
