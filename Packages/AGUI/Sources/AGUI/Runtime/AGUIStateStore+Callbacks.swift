import Foundation

extension AGUIStateStore {
    /// Executes a stateless `callback` action against an AGUI-compatible backend endpoint
    /// (Cloud Run, n8n Webhook, or `mockServices`) and applies the returned `AGUIServerResponse` directive.
    func executeCallback(
        id: String?,
        event: String?,
        rawEndpoint: String,
        method: AGUIHTTPMethod?,
        headers: [String: String]?,
        data: AGUINavigationData?,
        includeAppState: [String]?,
        loadingKey: String?,
        errorKey: String?,
        cancelPrevious: Bool?,
        onSuccess: [AGUIAction]?,
        onError: [AGUIAction]?,
        context: AGUIActionExecutionContext
    ) {
        let interpolatedEndpoint = interpolate(rawEndpoint, scope: context.scope)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedMethod = method ?? .post
        let resolvedPayload = data?.resolve(from: self, scope: context.scope) ?? [:]

        var resolvedHeaders: [String: String] = [:]
        if let headers {
            for (key, value) in headers {
                resolvedHeaders[key] = interpolate(value, scope: context.scope)
            }
        }

        // Attach standardized AGUI protocol headers (without overriding explicit user headers).
        Self.setHeaderIfAbsent("X-AGUI-Schema-Version", value: AGUIDocument.currentSchemaVersion, in: &resolvedHeaders)
        Self.setHeaderIfAbsent("X-AGUI-Platform", value: AGUICallbackContext.currentPlatform, in: &resolvedHeaders)
        if let docId = context.document?.id, !docId.isEmpty {
            Self.setHeaderIfAbsent("X-AGUI-App-Id", value: AGUISecureStore.normalizeAppId(docId), in: &resolvedHeaders)
        }
        let cache = context.blockResolver?.cache ?? .shared
        if let cachedHeader = cache.cachedBlocksHeaderValue() {
            Self.setHeaderIfAbsent(AGUIBlockCache.cachedBlocksHeaderName, value: cachedHeader, in: &resolvedHeaders)
        }
        if resolvedMethod == .post || resolvedMethod == .put || resolvedMethod == .patch {
            Self.setHeaderIfAbsent("Idempotency-Key", value: UUID().uuidString, in: &resolvedHeaders)
        }

        var includedApp: [String: AGUIValue]? = nil
        if let includeAppState, !includeAppState.isEmpty {
            var selected: [String: AGUIValue] = [:]
            for key in includeAppState {
                if let value = appState.value(forPath: key) {
                    selected[key] = value
                }
            }
            if !selected.isEmpty {
                includedApp = selected
            }
        }

        let requestParameters: [String: AGUIValue]
        if resolvedMethod == .get || resolvedMethod == .delete {
            var flat = resolvedPayload
            if let event, !event.isEmpty, flat["event"] == nil {
                flat["event"] = .string(interpolate(event, scope: context.scope))
            }
            if let includedApp {
                for (k, v) in includedApp where flat[k] == nil {
                    flat[k] = v
                }
            }
            requestParameters = flat
        } else {
            let envelope = AGUICallbackEnvelope(
                event: interpolate(event ?? interpolatedEndpoint, scope: context.scope),
                appId: context.document.map { AGUISecureStore.normalizeAppId($0.id) },
                screenId: Self.screenId(from: context.document?.id),
                schemaVersion: AGUIDocument.currentSchemaVersion,
                payload: resolvedPayload,
                appState: includedApp
            )
            if let encoded = try? JSONEncoder().encode(envelope),
               let aguiValue = try? JSONDecoder().decode(AGUIValue.self, from: encoded),
               case .object(let dict) = aguiValue {
                requestParameters = dict
            } else {
                requestParameters = ["payload": .object(resolvedPayload)]
            }
        }

        let request = AGUINetworkRequest(
            url: interpolatedEndpoint,
            baseURL: context.sourceURL,
            method: resolvedMethod,
            headers: resolvedHeaders,
            parameters: requestParameters,
            encoding: .automatic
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

                let directive: AGUIServerResponse
                if response.data.isEmpty {
                    directive = AGUIServerResponse()
                } else {
                    do {
                        directive = try JSONDecoder().decode(AGUIServerResponse.self, from: response.data)
                    } catch {
                        throw AGUINetworkError.decodingFailed(
                            "Invalid AGUIServerResponse: \(error.localizedDescription)"
                        )
                    }
                }

                var callbackContext = context
                if let imports = directive.imports, !imports.isEmpty {
                    let resolver = context.blockResolver ?? AGUIBlockResolver()
                    let importResult = await resolver.resolveAll(
                        imports,
                        sourceURL: context.sourceURL,
                        networkController: controller,
                        policy: .cacheFirst
                    )
                    guard isCurrent() else { return }
                    if !importResult.resolved.isEmpty, let doc = callbackContext.document {
                        callbackContext.document = doc.applyingResolvedBlocks(importResult.resolved)
                    }
                }

                var clearUpdates: [String: AGUIValue] = [:]
                if let loadingKey, !loadingKey.isEmpty {
                    clearUpdates[loadingKey] = .bool(false)
                }
                if let errorKey, !errorKey.isEmpty {
                    clearUpdates[errorKey] = .string("")
                }
                if !clearUpdates.isEmpty {
                    self.merge(clearUpdates)
                }

                self.applyServerResponse(directive, context: callbackContext)

                if let onSuccess, !onSuccess.isEmpty {
                    self.execute(onSuccess, context: callbackContext)
                }
            } catch is CancellationError {
                if isCurrent(), let loadingKey, !loadingKey.isEmpty {
                    self.set(loadingKey, to: .bool(false))
                }
            } catch {
                guard isCurrent() else { return }
                var errorUpdates: [String: AGUIValue] = [:]
                if let loadingKey, !loadingKey.isEmpty {
                    errorUpdates[loadingKey] = .bool(false)
                }
                if let errorKey, !errorKey.isEmpty {
                    errorUpdates[errorKey] = .string(error.localizedDescription)
                }
                if !errorUpdates.isEmpty {
                    self.merge(errorUpdates)
                }
                if let onError, !onError.isEmpty {
                    self.execute(onError, context: context)
                }
            }
        }
    }

    /// Applies a decoded `AGUIServerResponse` directive (state, appState, slots, screens, refresh, prefetch, actions,
    /// and direct `screen`/`templateRef` hydration).
    public func applyServerResponse(
        _ response: AGUIServerResponse,
        context: AGUIActionExecutionContext
    ) {
        if let appUpdates = response.appState, !appUpdates.isEmpty {
            appState.merge(appUpdates)
        }
        if let stateUpdates = response.state, !stateUpdates.isEmpty {
            merge(stateUpdates)
        }
        if let slots = response.slots, !slots.isEmpty {
            for (slotId, update) in slots {
                slotOverrides[slotId] = update
            }
        }

        // Attach any server-delivered screen fragments onto a derived context document
        // so `response.actions` can immediately navigate to them by `screenId`.
        var childContext = context
        if let deliveredScreens = response.screens, !deliveredScreens.isEmpty, var doc = context.document {
            for (screenId, screen) in deliveredScreens {
                doc.screens[screenId] = screen
            }
            childContext.document = doc
        }

        // Apply tri-state server refresh control.
        switch response.refresh {
        case .unchanged:
            break
        case .stop:
            stopRefresh()
        case .set(let policy):
            startRefresh(policy: policy, context: childContext)
        }

        // Warm any post-response prefetch or import blocks in the background.
        var blocksToWarm: [AGUIBlockReference] = []
        if let imports = response.imports, !imports.isEmpty {
            blocksToWarm.append(contentsOf: imports)
        }
        if let prefetch = response.prefetch, !prefetch.isEmpty {
            blocksToWarm.append(contentsOf: prefetch)
        }
        if !blocksToWarm.isEmpty {
            schedulePrefetch(blocksToWarm, context: childContext)
        }

        // Execute server-directed actions.
        if let actions = response.actions, !actions.isEmpty {
            execute(actions, context: childContext)
        }

        // Handle top-level hydrated screen or `templateRef` navigation when provided directly.
        if let inlineScreen = response.screen {
            let presentation = response.presentation ?? .push
            var hydratedScreen = inlineScreen
            if let responseState = response.state, !responseState.isEmpty {
                hydratedScreen.state.merge(responseState) { _, newer in newer }
            }
            childContext.navigation?.navigate(
                presentation: presentation,
                destination: .inlineScreen(
                    screen: hydratedScreen,
                    screenId: response.screenId,
                    title: hydratedScreen.title
                ),
                data: nil,
                fromDocument: childContext.document,
                store: self,
                sourceURL: childContext.sourceURL,
                scope: childContext.scope,
                blockCache: childContext.blockResolver?.cache ?? .shared
            )
        } else if let templateRef = response.templateRef, !templateRef.isEmpty {
            let resolver = childContext.blockResolver ?? AGUIBlockResolver()
            let cache = resolver.cache
            let presentation = response.presentation ?? .push
            if var templateScreen = childContext.document?.screens[templateRef] ?? cache.cachedScreen(id: templateRef) {
                if let responseState = response.state, !responseState.isEmpty {
                    templateScreen.state.merge(responseState) { _, newer in newer }
                }
                childContext.navigation?.navigate(
                    presentation: presentation,
                    destination: .inlineScreen(
                        screen: templateScreen,
                        screenId: response.screenId ?? templateRef,
                        title: templateScreen.title
                    ),
                    data: nil,
                    fromDocument: childContext.document,
                    store: self,
                    sourceURL: childContext.sourceURL,
                    scope: childContext.scope,
                    blockCache: cache
                )
            } else if let imports = response.imports, !imports.isEmpty {
                let baseContext = childContext
                let controller = baseContext.networkController ?? AGUINetworkController.shared
                let responseState = response.state
                let responseScreenId = response.screenId
                requestScheduler.run(id: nil, cancelPrevious: false) { [weak self] isCurrent in
                    guard let self else { return }
                    let result = await resolver.resolveAll(
                        imports,
                        sourceURL: baseContext.sourceURL,
                        networkController: controller,
                        policy: .cacheFirst
                    )
                    guard isCurrent() else { return }
                    var updatedContext = baseContext
                    if !result.resolved.isEmpty, let doc = updatedContext.document {
                        updatedContext.document = doc.applyingResolvedBlocks(result.resolved)
                    }
                    if var templateScreen = updatedContext.document?.screens[templateRef] ?? cache.cachedScreen(id: templateRef) {
                        if let responseState, !responseState.isEmpty {
                            templateScreen.state.merge(responseState) { _, newer in newer }
                        }
                        updatedContext.navigation?.navigate(
                            presentation: presentation,
                            destination: .inlineScreen(
                                screen: templateScreen,
                                screenId: responseScreenId ?? templateRef,
                                title: templateScreen.title
                            ),
                            data: nil,
                            fromDocument: updatedContext.document,
                            store: self,
                            sourceURL: updatedContext.sourceURL,
                            scope: updatedContext.scope,
                            blockCache: cache
                        )
                    }
                }
            }
        }
    }

    // MARK: - Payload-Driven Refresh

    /// Starts (or replaces) the screen's payload-driven `AGUIRefreshPolicy` loop.
    public func startRefresh(
        policy: AGUIRefreshPolicy,
        context: AGUIActionExecutionContext
    ) {
        if let stopWhen = policy.stopWhen, !stopWhen.isEmpty,
           evaluateCondition(stopWhen, scope: context.scope) {
            stopRefresh()
            return
        }
        guard let endpoint = policy.endpoint?.trimmingCharacters(in: .whitespacesAndNewlines),
              !endpoint.isEmpty else {
            return
        }

        refreshController.start(
            policy: policy,
            context: context,
            minimumInterval: minimumRefreshInterval
        ) { [weak self] activePolicy, tickContext in
            self?.performRefreshTick(policy: activePolicy, context: tickContext)
        }
    }

    /// Stops any active payload-driven refresh loop.
    public func stopRefresh() {
        refreshController.stop()
        cancelRequest(id: "__agui_refresh_policy__")
    }

    func resumeRefreshIfNeeded(context: AGUIActionExecutionContext) {
        refreshController.resumeIfNeeded(
            context: context,
            minimumInterval: minimumRefreshInterval
        ) { [weak self] activePolicy, tickContext in
            self?.performRefreshTick(policy: activePolicy, context: tickContext)
        }
    }

    private func performRefreshTick(
        policy: AGUIRefreshPolicy,
        context: AGUIActionExecutionContext
    ) {
        if let stopWhen = policy.stopWhen, !stopWhen.isEmpty,
           evaluateCondition(stopWhen, scope: context.scope) {
            stopRefresh()
            return
        }
        guard let endpoint = policy.endpoint, !endpoint.isEmpty else { return }

        executeCallback(
            id: "__agui_refresh_policy__",
            event: policy.event ?? "refresh",
            rawEndpoint: endpoint,
            method: policy.method ?? .get,
            headers: policy.headers,
            data: policy.data,
            includeAppState: policy.includeAppState,
            loadingKey: nil,
            errorKey: nil,
            cancelPrevious: true,
            onSuccess: nil,
            onError: nil,
            context: context
        )
    }

    // MARK: - Native Feedback & Auth Token Actions

    func executeToast(
        message: String,
        style: AGUIToastStyle?,
        duration: Double?,
        context: AGUIActionExecutionContext
    ) {
        let resolvedMessage = interpolate(message, scope: context.scope)
        let toast = AGUIToastMessage(
            message: resolvedMessage,
            style: style ?? .info,
            duration: duration ?? 3.0
        )
        context.navigation?.showToast(toast)
    }

    func executeAlert(
        title: String,
        message: String?,
        buttons: [AGUIAlertButton]?,
        context: AGUIActionExecutionContext
    ) {
        let resolvedTitle = interpolate(title, scope: context.scope)
        let resolvedMessage = message.map { interpolate($0, scope: context.scope) }
        let resolvedButtons: [AGUIAlertButton]
        if let buttons, !buttons.isEmpty {
            resolvedButtons = buttons.map { button in
                AGUIAlertButton(
                    label: interpolate(button.label, scope: context.scope),
                    role: button.role,
                    actions: button.actions
                )
            }
        } else {
            resolvedButtons = [AGUIAlertButton(label: "OK", role: .cancel, actions: [])]
        }

        let presentation = AGUIAlertPresentation(
            title: resolvedTitle,
            message: resolvedMessage,
            isConfirmationDialog: false,
            buttons: resolvedButtons
        )
        context.navigation?.presentAlert(presentation, store: self, context: context)
    }

    func executeConfirm(
        title: String,
        message: String?,
        confirmLabel: String?,
        cancelLabel: String?,
        confirmRole: AGUIButtonRole?,
        onConfirm: [AGUIAction],
        onCancel: [AGUIAction]?,
        context: AGUIActionExecutionContext
    ) {
        let resolvedTitle = interpolate(title, scope: context.scope)
        let resolvedMessage = message.map { interpolate($0, scope: context.scope) }
        let confirmButton = AGUIAlertButton(
            label: interpolate(confirmLabel ?? "Confirm", scope: context.scope),
            role: confirmRole,
            actions: onConfirm
        )
        let cancelButton = AGUIAlertButton(
            label: interpolate(cancelLabel ?? "Cancel", scope: context.scope),
            role: .cancel,
            actions: onCancel ?? []
        )

        let presentation = AGUIAlertPresentation(
            title: resolvedTitle,
            message: resolvedMessage,
            isConfirmationDialog: true,
            buttons: [confirmButton, cancelButton]
        )
        context.navigation?.presentAlert(presentation, store: self, context: context)
    }

    func executeSetAuthToken(
        token: String?,
        tokenKey: String?,
        fromStateKey: String? = nil,
        context: AGUIActionExecutionContext
    ) {
        guard let appId = context.document?.id, !appId.isEmpty else { return }
        let resolvedToken: String?
        if let token {
            resolvedToken = interpolate(token, scope: context.scope)
        } else if let fromStateKey, !fromStateKey.isEmpty {
            resolvedToken = value(forPath: fromStateKey, scope: context.scope)?.displayString
        } else {
            resolvedToken = nil
        }
        let store = context.secureStore ?? .shared
        store.setToken(
            resolvedToken,
            forAppId: appId,
            key: tokenKey ?? AGUISecureStore.defaultTokenKey
        )
    }

    func executeClearAuthToken(
        tokenKey: String?,
        context: AGUIActionExecutionContext
    ) {
        guard let appId = context.document?.id, !appId.isEmpty else { return }
        let store = context.secureStore ?? .shared
        if let tokenKey, !tokenKey.isEmpty {
            store.clearToken(forAppId: appId, key: tokenKey)
        } else {
            store.clearAllTokens(forAppId: appId)
        }
    }

    // MARK: - Imperative External URL / Deep-Link Handoff (`openUrl`)

    func executeOpenUrl(
        rawURL: String?,
        fromStateKey: String?,
        rawFallbackURL: String?,
        onSuccess: [AGUIAction]?,
        onFailure: [AGUIAction]?,
        context: AGUIActionExecutionContext
    ) {
        let primaryCandidate: String? = {
            if let rawURL {
                let interpolated = interpolate(rawURL, scope: context.scope)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !interpolated.isEmpty {
                    return interpolated
                }
            }
            if let fromStateKey, !fromStateKey.isEmpty,
               let stateString = value(forPath: fromStateKey, scope: context.scope)?.stringValue {
                let trimmed = stateString.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty {
                    return trimmed
                }
            }
            return nil
        }()

        let fallbackCandidate: String? = rawFallbackURL.flatMap { raw in
            let interpolated = interpolate(raw, scope: context.scope)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return interpolated.isEmpty ? nil : interpolated
        }

        let opener = context.urlOpener ?? AGUIURLOpener.shared

        if let primaryCandidate {
            switch AGUIURLOpener.validate(primaryCandidate) {
            case .success(let primaryURL):
                Task { @MainActor [weak self] in
                    let opened = await opener.open(primaryURL)
                    if opened {
                        if let self, let onSuccess, !onSuccess.isEmpty {
                            self.execute(onSuccess, context: context)
                        }
                        return
                    }

                    if let fallbackCandidate {
                        switch AGUIURLOpener.validate(fallbackCandidate) {
                        case .success(let fallbackURL):
                            let fallbackOpened = await opener.open(fallbackURL)
                            if fallbackOpened {
                                if let self, let onSuccess, !onSuccess.isEmpty {
                                    self.execute(onSuccess, context: context)
                                }
                            } else {
                                self?.handleOpenURLFailure(
                                    error: .openFailed(fallbackURL),
                                    onFailure: onFailure,
                                    context: context
                                )
                            }
                        case .failure(let fallbackError):
                            self?.handleOpenURLFailure(
                                error: fallbackError,
                                onFailure: onFailure,
                                context: context
                            )
                        }
                        return
                    }

                    self?.handleOpenURLFailure(
                        error: .openFailed(primaryURL),
                        onFailure: onFailure,
                        context: context
                    )
                }

            case .failure(.blockedScheme(let scheme)):
                // Never fall back silently on a security-blocked scheme.
                handleOpenURLFailure(
                    error: .blockedScheme(scheme),
                    onFailure: onFailure,
                    context: context
                )

            case .failure(let primaryError):
                if let fallbackCandidate {
                    openValidatedFallback(
                        fallbackCandidate,
                        opener: opener,
                        onSuccess: onSuccess,
                        onFailure: onFailure,
                        context: context
                    )
                } else {
                    handleOpenURLFailure(
                        error: primaryError,
                        onFailure: onFailure,
                        context: context
                    )
                }
            }
            return
        }

        if let fallbackCandidate {
            openValidatedFallback(
                fallbackCandidate,
                opener: opener,
                onSuccess: onSuccess,
                onFailure: onFailure,
                context: context
            )
            return
        }

        handleOpenURLFailure(
            error: .emptyURL,
            onFailure: onFailure,
            context: context
        )
    }

    private func openValidatedFallback(
        _ fallbackCandidate: String,
        opener: any AGUIURLOpening,
        onSuccess: [AGUIAction]?,
        onFailure: [AGUIAction]?,
        context: AGUIActionExecutionContext
    ) {
        switch AGUIURLOpener.validate(fallbackCandidate) {
        case .success(let fallbackURL):
            Task { @MainActor [weak self] in
                let opened = await opener.open(fallbackURL)
                if opened {
                    if let self, let onSuccess, !onSuccess.isEmpty {
                        self.execute(onSuccess, context: context)
                    }
                } else {
                    self?.handleOpenURLFailure(
                        error: .openFailed(fallbackURL),
                        onFailure: onFailure,
                        context: context
                    )
                }
            }
        case .failure(let error):
            handleOpenURLFailure(
                error: error,
                onFailure: onFailure,
                context: context
            )
        }
    }

    private func handleOpenURLFailure(
        error: AGUIURLOpenError,
        onFailure: [AGUIAction]?,
        context: AGUIActionExecutionContext
    ) {
        recordJavaScriptLog(AGUIJavaScriptLogEntry(
            bindingId: "openUrl",
            level: .warn,
            message: error.localizedDescription
        ))
        if let onFailure, !onFailure.isEmpty {
            execute(onFailure, context: context)
        } else {
            context.navigation?.showToast(
                AGUIToastMessage(
                    message: error.localizedDescription,
                    style: .error,
                    duration: 3.0
                )
            )
        }
    }

    // MARK: - Helpers

    private static func setHeaderIfAbsent(_ name: String, value: String, in headers: inout [String: String]) {
        guard !headers.keys.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else {
            return
        }
        headers[name] = value
    }

    private static func screenId(from documentId: String?) -> String? {
        guard let documentId, let hashIndex = documentId.firstIndex(of: "#") else {
            return "root"
        }
        let suffix = String(documentId[documentId.index(after: hashIndex)...])
        return suffix.isEmpty ? "root" : suffix
    }
}
