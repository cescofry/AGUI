import Foundation

extension AGUIStateStore {
    // MARK: - Reactive JavaScript Binding Runtime
    // TODO: Extract reactive binding orchestration into a dedicated `AGUIBindingCoordinator`
    // once native composable state/validation binders are designed so both JS and native binders share one pipeline.

    func recordJavaScriptLog(_ entry: AGUIJavaScriptLogEntry) {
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

    func executeJavaScriptAction(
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

    func notifyStateChanged(_ changedKeys: Set<String>) {
        guard !changedKeys.isEmpty, !bindings.isEmpty else { return }
        if isEvaluatingBindings {
            pendingChangedKeys.formUnion(changedKeys)
            return
        }
        runReactiveBindings(changedKeys: changedKeys, initialEvaluation: false, context: activeContext)
    }

    func runReactiveBindings(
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
