import Foundation
import SwiftUI

extension AGUIStateStore {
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
        if context.document != nil || context.navigation != nil || context.registry != nil || context.sourceURL != nil || context.networkController != nil || context.permissionManager != nil || context.blockResolver != nil || context.secureStore != nil || context.urlOpener != nil {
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
                scope: context.scope,
                blockCache: context.blockResolver?.cache ?? .shared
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

        case .callback(
            let id,
            let event,
            let endpoint,
            let method,
            let headers,
            let data,
            let includeAppState,
            let loadingKey,
            let errorKey,
            let cancelPrevious,
            let onSuccess,
            let onError
        ):
            executeCallback(
                id: id,
                event: event,
                rawEndpoint: endpoint,
                method: method,
                headers: headers,
                data: data,
                includeAppState: includeAppState,
                loadingKey: loadingKey,
                errorKey: errorKey,
                cancelPrevious: cancelPrevious,
                onSuccess: onSuccess,
                onError: onError,
                context: context
            )

        case .stopRefresh:
            stopRefresh()

        case .toast(let message, let style, let duration):
            executeToast(message: message, style: style, duration: duration, context: context)

        case .alert(let title, let message, let buttons):
            executeAlert(title: title, message: message, buttons: buttons, context: context)

        case .confirm(let title, let message, let confirmLabel, let cancelLabel, let confirmRole, let onConfirm, let onCancel):
            executeConfirm(
                title: title,
                message: message,
                confirmLabel: confirmLabel,
                cancelLabel: cancelLabel,
                confirmRole: confirmRole,
                onConfirm: onConfirm,
                onCancel: onCancel,
                context: context
            )

        case .setAuthToken(let token, let tokenKey, let fromStateKey):
            executeSetAuthToken(token: token, tokenKey: tokenKey, fromStateKey: fromStateKey, context: context)

        case .clearAuthToken(let tokenKey):
            executeClearAuthToken(tokenKey: tokenKey, context: context)

        case .openUrl(let url, let fromStateKey, let fallbackUrl, let onSuccess, let onFailure):
            executeOpenUrl(
                rawURL: url,
                fromStateKey: fromStateKey,
                rawFallbackURL: fallbackUrl,
                onSuccess: onSuccess,
                onFailure: onFailure,
                context: context
            )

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

        case .invokeAction(let name, let data):
            executeNamedActionMacro(name: name, data: data, context: context)

        case .prefetch(let blocks):
            schedulePrefetch(blocks, context: context)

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
        let cache = context.blockResolver?.cache ?? .shared
        if let cachedHeader = cache.cachedBlocksHeaderValue(),
           !resolvedHeaders.keys.contains(where: { $0.caseInsensitiveCompare(AGUIBlockCache.cachedBlocksHeaderName) == .orderedSame }) {
            resolvedHeaders[AGUIBlockCache.cachedBlocksHeaderName] = cachedHeader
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

    private func executeNamedActionMacro(
        name: String,
        data: AGUINavigationData?,
        context: AGUIActionExecutionContext
    ) {
        guard context.macroDepth < Self.maxActionMacroDepth else {
            recordJavaScriptLog(AGUIJavaScriptLogEntry(
                bindingId: "invokeAction:\(name)",
                level: .warn,
                message: "Stopped recursive invokeAction '\(name)' after \(Self.maxActionMacroDepth) nested calls."
            ))
            return
        }
        guard let macroActions = context.document?.actions[name], !macroActions.isEmpty else {
            recordJavaScriptLog(AGUIJavaScriptLogEntry(
                bindingId: "invokeAction:\(name)",
                level: .warn,
                message: "Named action macro '\(name)' was not found in document.actions."
            ))
            return
        }

        var childContext = context
        childContext.macroDepth += 1
        if let data {
            let resolvedParams = data.resolve(from: self, scope: context.scope)
            if !resolvedParams.isEmpty {
                childContext.scope = context.scope.merging(.params(resolvedParams))
            }
        }
        execute(macroActions, context: childContext)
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
}
