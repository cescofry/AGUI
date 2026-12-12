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
    public let actionRegistry: AGUIActionRegistry?
    public let onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)?
    public let resourceBundle: Bundle

    @State private var store: AGUIStateStore
    @State private var resolvedNetworkController: any AGUINetworkControlling

    public init(
        document: AGUIDocument,
        navigationTitle: String? = nil,
        sourceURL: URL? = nil,
        activationInput: [String: AGUIValue] = [:],
        appState: AGUIAppStateStore? = nil,
        navigationController: AGUINavigationController? = nil,
        networkController: any AGUINetworkControlling = AGUINetworkController.shared,
        permissionManager: AGUIPermissionManager = .shared,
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
        self.actionRegistry = actionRegistry
        self.onJavaScriptLog = onJavaScriptLog
        self.resourceBundle = resourceBundle

        var seededState = document.state
        seededState["$input"] = .object(activationInput)
        let resolvedAppState = appState ?? AGUIAppStateStore(document: document)
        self._store = State(
            initialValue: AGUIStateStore(
                initialValues: seededState,
                bindings: document.bindings,
                appState: resolvedAppState,
                onJavaScriptLog: onJavaScriptLog
            )
        )
        let effectiveNetwork: any AGUINetworkControlling
        if !document.mockServices.isEmpty && !(networkController is AGUIMockServiceNetworkController) {
            effectiveNetwork = AGUIMockServiceNetworkController(
                endpoints: document.mockServices,
                initialState: document.mockServerState,
                fallback: networkController
            )
        } else {
            effectiveNetwork = networkController
        }
        self._resolvedNetworkController = State(initialValue: effectiveNetwork)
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
        self.actionRegistry = actionRegistry
        self.onJavaScriptLog = onJavaScriptLog
        self.resourceBundle = resourceBundle
        if let onJavaScriptLog {
            store.onJavaScriptLog = onJavaScriptLog
        }
        self._store = State(initialValue: store)
        let effectiveNetwork: any AGUINetworkControlling
        if !document.mockServices.isEmpty && !(networkController is AGUIMockServiceNetworkController) {
            effectiveNetwork = AGUIMockServiceNetworkController(
                endpoints: document.mockServices,
                initialState: document.mockServerState,
                fallback: networkController
            )
        } else {
            effectiveNetwork = networkController
        }
        self._resolvedNetworkController = State(initialValue: effectiveNetwork)
    }

    private var actionContext: AGUIActionExecutionContext {
        AGUIActionExecutionContext(
            document: document,
            sourceURL: sourceURL,
            registry: actionRegistry,
            navigation: navigationController,
            networkController: resolvedNetworkController,
            permissionManager: permissionManager,
            activationInput: activationInput
        )
    }

    public var body: some View {
        let content = AGUINodeView(
            node: document.root,
            document: document,
            store: store,
            actionContext: actionContext,
            resourceBundle: resourceBundle
        )
        .onAppear {
            store.activate(
                input: activationInput,
                lifecycle: document.lifecycle,
                context: actionContext
            )
        }
        .onDisappear {
            store.deactivate(
                lifecycle: document.lifecycle,
                context: actionContext
            )
        }

        if let navigationTitle {
            content
                .navigationTitle(store.interpolate(navigationTitle))
                .modifier(AGUINavigationBarDisplayModifier(mode: document.navigationBarDisplayMode))
        } else {
            content
                .modifier(AGUINavigationBarDisplayModifier(mode: document.navigationBarDisplayMode))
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
