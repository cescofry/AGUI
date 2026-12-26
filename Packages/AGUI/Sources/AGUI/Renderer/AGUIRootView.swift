import SwiftUI

/// Top-level SwiftUI view that renders a single `AGUIDocument` with lifecycle and reactive binding support.
/// For full multi-screen push/modal navigation, use `AGUINavigationContainer`.
public struct AGUIRootView: View {
    public let document: AGUIDocument
    public let navigationTitle: String?
    public let sourceURL: URL?
    public let activationInput: [String: AGUIValue]
    public let navigationController: AGUINavigationController?
    public let networkController: any AGUINetworkControlling
    public let permissionManager: AGUIPermissionManager
    public let blockResolver: AGUIBlockResolver
    public let urlOpener: any AGUIURLOpening
    public let actionRegistry: AGUIActionRegistry?
    public let onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)?
    public let resourceBundle: Bundle

    @State private var store: AGUIStateStore
    @State private var resolvedNetworkController: any AGUINetworkControlling
    @State private var effectiveDocument: AGUIDocument

    public init(
        document: AGUIDocument,
        navigationTitle: String? = nil,
        sourceURL: URL? = nil,
        activationInput: [String: AGUIValue] = [:],
        appState: AGUIAppStateStore? = nil,
        navigationController: AGUINavigationController? = nil,
        networkController: any AGUINetworkControlling = AGUINetworkController.shared,
        permissionManager: AGUIPermissionManager = .shared,
        blockResolver: AGUIBlockResolver = AGUIBlockResolver(),
        urlOpener: any AGUIURLOpening = AGUIURLOpener.shared,
        actionRegistry: AGUIActionRegistry? = nil,
        onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)? = nil,
        resourceBundle: Bundle = .main
    ) {
        self.document = document
        self.navigationTitle = navigationTitle
        self.sourceURL = sourceURL
        self.activationInput = activationInput
        self.navigationController = navigationController
        self.networkController = networkController
        self.permissionManager = permissionManager
        self.blockResolver = blockResolver
        self.urlOpener = urlOpener
        self.actionRegistry = actionRegistry
        self.onJavaScriptLog = onJavaScriptLog
        self.resourceBundle = resourceBundle

        let cachedBlocks = blockResolver.resolveCachedSynchronously(document.imports, sourceURL: sourceURL)
        let mergedDocument = document.applyingResolvedBlocks(cachedBlocks)
        self._effectiveDocument = State(initialValue: mergedDocument)

        var seededState = mergedDocument.state
        seededState["$input"] = .object(activationInput)
        let resolvedAppState = appState ?? AGUIAppStateStore(document: mergedDocument)
        self._store = State(
            initialValue: AGUIStateStore(
                initialValues: seededState,
                bindings: mergedDocument.bindings,
                appState: resolvedAppState,
                onJavaScriptLog: onJavaScriptLog
            )
        )
        self._resolvedNetworkController = State(
            initialValue: AGUIDomainGuardNetworkController.wrapIfNeeded(
                document: mergedDocument,
                wrapped: AGUIMockServiceNetworkController.wrapIfNeeded(
                    document: mergedDocument,
                    fallback: networkController
                )
            )
        )
    }

    public init(
        document: AGUIDocument,
        store: AGUIStateStore,
        navigationTitle: String? = nil,
        sourceURL: URL? = nil,
        activationInput: [String: AGUIValue] = [:],
        navigationController: AGUINavigationController? = nil,
        networkController: any AGUINetworkControlling = AGUINetworkController.shared,
        permissionManager: AGUIPermissionManager = .shared,
        blockResolver: AGUIBlockResolver = AGUIBlockResolver(),
        urlOpener: any AGUIURLOpening = AGUIURLOpener.shared,
        actionRegistry: AGUIActionRegistry? = nil,
        onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)? = nil,
        resourceBundle: Bundle = .main
    ) {
        self.document = document
        self.navigationTitle = navigationTitle
        self.sourceURL = sourceURL
        self.activationInput = activationInput
        self.navigationController = navigationController
        self.networkController = networkController
        self.permissionManager = permissionManager
        self.blockResolver = blockResolver
        self.urlOpener = urlOpener
        self.actionRegistry = actionRegistry
        self.onJavaScriptLog = onJavaScriptLog
        self.resourceBundle = resourceBundle
        if let onJavaScriptLog {
            store.onJavaScriptLog = onJavaScriptLog
        }
        let cachedBlocks = blockResolver.resolveCachedSynchronously(document.imports, sourceURL: sourceURL)
        let mergedDocument = document.applyingResolvedBlocks(cachedBlocks)
        self._effectiveDocument = State(initialValue: mergedDocument)
        self._store = State(initialValue: store)
        self._resolvedNetworkController = State(
            initialValue: AGUIDomainGuardNetworkController.wrapIfNeeded(
                document: mergedDocument,
                wrapped: AGUIMockServiceNetworkController.wrapIfNeeded(
                    document: mergedDocument,
                    fallback: networkController
                )
            )
        )
    }

    private var actionContext: AGUIActionExecutionContext {
        AGUIActionExecutionContext(
            document: effectiveDocument,
            sourceURL: sourceURL,
            registry: actionRegistry,
            navigation: navigationController,
            networkController: resolvedNetworkController,
            permissionManager: permissionManager,
            blockResolver: blockResolver,
            urlOpener: urlOpener,
            activationInput: activationInput
        )
    }

    public var body: some View {
        let content = AGUINodeView(
            node: effectiveDocument.root,
            document: effectiveDocument,
            store: store,
            actionContext: actionContext,
            resourceBundle: resourceBundle
        )
        .onAppear {
            store.activate(
                input: activationInput,
                lifecycle: effectiveDocument.lifecycle,
                context: actionContext
            )
            if !effectiveDocument.prefetch.isEmpty {
                store.schedulePrefetch(effectiveDocument.prefetch, context: actionContext)
            }
        }
        .onDisappear {
            store.deactivate(
                lifecycle: effectiveDocument.lifecycle,
                context: actionContext
            )
        }
        .onChange(of: document) { _, updatedDocument in
            let cached = blockResolver.resolveCachedSynchronously(updatedDocument.imports, sourceURL: sourceURL)
            effectiveDocument = updatedDocument.applyingResolvedBlocks(cached)
        }
        .task(id: document.id) {
            guard !document.imports.isEmpty else { return }
            let result = await blockResolver.resolveAll(
                document.imports,
                sourceURL: sourceURL,
                networkController: resolvedNetworkController,
                policy: .cacheFirst
            )
            guard !Task.isCancelled, !result.resolved.isEmpty else { return }
            effectiveDocument = document.applyingResolvedBlocks(result.resolved)
        }

        if let navigationTitle {
            content
                .navigationTitle(store.interpolate(navigationTitle))
                .modifier(AGUINavigationBarDisplayModifier(mode: effectiveDocument.navigationBarDisplayMode))
        } else {
            content
                .modifier(AGUINavigationBarDisplayModifier(mode: effectiveDocument.navigationBarDisplayMode))
        }
    }
}

private struct AGUINavigationBarDisplayModifier: ViewModifier {
    let mode: AGUINavigationBarDisplayMode?

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        switch mode {
        case .inline:
            content.navigationBarTitleDisplayMode(.inline)
        case .large:
            content.navigationBarTitleDisplayMode(.large)
        case .hidden:
            content.toolbar(.hidden, for: .navigationBar)
        case .automatic, .none:
            content
        }
        #else
        content
        #endif
    }
}
