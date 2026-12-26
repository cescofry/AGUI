import SwiftUI

/// Embeds a secondary screen from `document.screens` inline inside a parent container (such as a `drawer`)
/// with its own isolated `AGUIStateStore`, `lifecycle`, and `bindings` while sharing `$app`, navigation,
/// network, and permissions with the host mini-app.
struct AGUIScreenSlotView: View {
    let slotId: String?
    let screenId: String?
    let screenIdBind: String?
    let data: AGUINavigationData?
    let document: AGUIDocument
    let store: AGUIStateStore
    let actionContext: AGUIActionExecutionContext
    let resourceBundle: Bundle

    init(
        slotId: String? = nil,
        screenId: String?,
        screenIdBind: String?,
        data: AGUINavigationData?,
        document: AGUIDocument,
        store: AGUIStateStore,
        actionContext: AGUIActionExecutionContext,
        resourceBundle: Bundle
    ) {
        self.slotId = slotId
        self.screenId = screenId
        self.screenIdBind = screenIdBind
        self.data = data
        self.document = document
        self.store = store
        self.actionContext = actionContext
        self.resourceBundle = resourceBundle
    }

    private var resolvedScreenId: String? {
        if let screenIdBind, !screenIdBind.isEmpty,
           let bound = store.value(forPath: screenIdBind, scope: actionContext.scope)?.stringValue,
           !bound.isEmpty {
            return bound
        }
        return screenId
    }

    static func resolveSlotOverride(
        slotId: String?,
        screenId: String?,
        resolvedScreenId: String?,
        overrides: [String: AGUISlotUpdate]
    ) -> AGUISlotUpdate? {
        if let slotId, !slotId.isEmpty, let bySlotId = overrides[slotId] {
            return bySlotId
        }
        if let activeID = resolvedScreenId, let direct = overrides[activeID] {
            return direct
        }
        if let screenId, let named = overrides[screenId] {
            return named
        }
        return nil
    }

    private var slotOverride: AGUISlotUpdate? {
        Self.resolveSlotOverride(
            slotId: slotId,
            screenId: screenId,
            resolvedScreenId: resolvedScreenId,
            overrides: store.slotOverrides
        )
    }

    private func resolveScreenDocument(for activeID: String) -> AGUIDocument? {
        if let override = slotOverride {
            if var screen = override.screen {
                if let extraState = override.state {
                    screen.state.merge(extraState) { _, newer in newer }
                }
                return document.makeScreenDocument(screen: screen, screenId: override.screenId ?? activeID)
            }
            if let templateRef = override.templateRef {
                let cache = actionContext.blockResolver?.cache ?? .shared
                if var template = document.screens[templateRef] ?? cache.cachedScreen(id: templateRef) {
                    if let extraState = override.state {
                        template.state.merge(extraState) { _, newer in newer }
                    }
                    return document.makeScreenDocument(screen: template, screenId: override.screenId ?? templateRef)
                }
            }
        }
        if let local = document.makeScreenDocument(screenId: activeID) {
            return local
        }
        let cache = actionContext.blockResolver?.cache ?? .shared
        if let cached = cache.cachedScreen(id: activeID) {
            return document.makeScreenDocument(screen: cached, screenId: activeID)
        }
        return nil
    }

    var body: some View {
        if let overrideNode = slotOverride?.node {
            AGUINodeView(
                node: overrideNode,
                document: document,
                store: store,
                actionContext: actionContext,
                resourceBundle: resourceBundle
            )
        } else if let activeID = resolvedScreenId,
           let screenDoc = resolveScreenDocument(for: activeID) {
            let input = data?.resolve(from: store, scope: actionContext.scope) ?? [:]
            AGUIRootView(
                document: screenDoc,
                navigationTitle: nil,
                sourceURL: actionContext.sourceURL,
                activationInput: input,
                appState: store.appState,
                navigationController: actionContext.navigation,
                networkController: actionContext.networkController ?? AGUINetworkController.shared,
                permissionManager: actionContext.permissionManager ?? .shared,
                blockResolver: actionContext.blockResolver ?? AGUIBlockResolver(),
                urlOpener: actionContext.urlOpener ?? AGUIURLOpener.shared,
                actionRegistry: actionContext.registry,
                onJavaScriptLog: store.onJavaScriptLog,
                resourceBundle: resourceBundle
            )
            .id(activeID)
        } else {
            EmptyView()
        }
    }
}

/// Inline remote slot view that hydrates a screen fragment or document from a backend URL
/// using the same 3-tier Zero-Wait resolution order (warm `AGUIBlockCache` → local `shell` → default loader)
/// without disturbing the host screen's navigation bar or sibling views.
struct AGUIRemoteSlotView: View {
    let rawURL: String
    let method: AGUIHTTPMethod?
    let headers: [String: String]?
    let data: AGUINavigationData?
    let shell: AGUIShellSpecification?
    let cacheBlockId: String?
    let document: AGUIDocument
    let store: AGUIStateStore
    let actionContext: AGUIActionExecutionContext
    let resourceBundle: Bundle

    @State private var loader = AGUIRemotePayloadLoader()
    @State private var reloadToken = UUID()

    private var blockResolver: AGUIBlockResolver {
        actionContext.blockResolver ?? AGUIBlockResolver()
    }

    private var resolvedInput: [String: AGUIValue] {
        data?.resolve(from: store, scope: actionContext.scope) ?? [:]
    }

    private var resolvedRequest: AGUINetworkRequest {
        let interpolatedURL = store.interpolate(rawURL, scope: actionContext.scope)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var resolvedHeaders: [String: String] = [:]
        if let headers {
            for (key, value) in headers {
                resolvedHeaders[key] = store.interpolate(value, scope: actionContext.scope)
            }
        }
        if let cachedHeader = blockResolver.cache.cachedBlocksHeaderValue(),
           !resolvedHeaders.keys.contains(where: { $0.caseInsensitiveCompare(AGUIBlockCache.cachedBlocksHeaderName) == .orderedSame }) {
            resolvedHeaders[AGUIBlockCache.cachedBlocksHeaderName] = cachedHeader
        }
        return AGUINetworkRequest(
            url: interpolatedURL,
            baseURL: actionContext.sourceURL,
            method: method ?? .get,
            headers: resolvedHeaders,
            parameters: resolvedInput,
            encoding: .automatic
        )
    }

    private var cachedDocument: AGUIDocument? {
        guard let cacheBlockId, !cacheBlockId.isEmpty,
              let cachedScreen = blockResolver.cache.cachedScreen(id: cacheBlockId) else {
            return nil
        }
        return document.makeScreenDocument(screen: cachedScreen, screenId: cacheBlockId)
    }

    private var shellDocument: AGUIDocument? {
        AGUINavigationController.resolveShellDocument(
            shell: shell,
            title: nil,
            fromDocument: document,
            blockCache: blockResolver.cache
        )
    }

    private var isLoaded: Bool {
        if case .loaded = loader.state { return true }
        return false
    }

    var body: some View {
        let request = resolvedRequest
        let input = resolvedInput
        let network = actionContext.networkController ?? AGUINetworkController.shared
        let permissions = actionContext.permissionManager ?? .shared

        Group {
            switch loader.state {
            case .idle, .loading:
                if let warmDoc = cachedDocument ?? shellDocument {
                    AGUIRootView(
                        document: warmDoc,
                        navigationTitle: nil,
                        sourceURL: try? request.resolvedURL(),
                        activationInput: input,
                        appState: store.appState,
                        navigationController: actionContext.navigation,
                        networkController: network,
                        permissionManager: permissions,
                        blockResolver: blockResolver,
                        urlOpener: actionContext.urlOpener ?? AGUIURLOpener.shared,
                        actionRegistry: actionContext.registry,
                        onJavaScriptLog: store.onJavaScriptLog,
                        resourceBundle: resourceBundle
                    )
                    .transition(.opacity)
                } else {
                    VStack(spacing: 8) {
                        ProgressView()
                    }
                    .frame(maxWidth: .infinity, minHeight: 80)
                }

            case .loaded(let loadedDoc, let finalURL):
                AGUIRootView(
                    document: loadedDoc,
                    navigationTitle: nil,
                    sourceURL: finalURL ?? actionContext.sourceURL,
                    activationInput: input,
                    appState: store.appState,
                    navigationController: actionContext.navigation,
                    networkController: network,
                    permissionManager: permissions,
                    blockResolver: blockResolver,
                    urlOpener: actionContext.urlOpener ?? AGUIURLOpener.shared,
                    actionRegistry: actionContext.registry,
                    onJavaScriptLog: store.onJavaScriptLog,
                    resourceBundle: resourceBundle
                )
                .id(loadedDoc.id + (finalURL?.absoluteString ?? ""))
                .transition(.opacity)

            case .failed(let message):
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.icloud")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Retry") {
                        reloadToken = UUID()
                    }
                    .font(.caption.weight(.semibold))
                    .buttonStyle(.bordered)
                }
                .padding(16)
                .frame(maxWidth: .infinity)
            }
        }
        .animation(.easeInOut(duration: 0.22), value: isLoaded)
        .task(id: "\(request.url)#\(reloadToken.uuidString)") {
            await loader.load(
                request: request,
                using: network,
                parentDocument: document,
                blockCache: blockResolver.cache,
                cacheBlockId: cacheBlockId
            )
        }
    }
}
