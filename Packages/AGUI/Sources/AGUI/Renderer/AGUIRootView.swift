import SwiftUI

/// Top-level SwiftUI view that renders a single `AGUIDocument` with lifecycle and reactive binding support.
/// For full multi-screen push/modal navigation, use `AGUINavigationContainer`.
public struct AGUIRootView: View {
    public let document: AGUIDocument
    public let navigationTitle: String?
    public let sourceURL: URL?
    public let activationInput: [String: AGUIValue]
    public let navigationController: AGUINavigationController?
    public let actionRegistry: AGUIActionRegistry?
    public let onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)?
    public let resourceBundle: Bundle

    @State private var store: AGUIStateStore

    public init(
        document: AGUIDocument,
        navigationTitle: String? = nil,
        sourceURL: URL? = nil,
        activationInput: [String: AGUIValue] = [:],
        navigationController: AGUINavigationController? = nil,
        actionRegistry: AGUIActionRegistry? = nil,
        onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)? = nil,
        resourceBundle: Bundle = .main
    ) {
        self.document = document
        self.navigationTitle = navigationTitle
        self.sourceURL = sourceURL
        self.activationInput = activationInput
        self.navigationController = navigationController
        self.actionRegistry = actionRegistry
        self.onJavaScriptLog = onJavaScriptLog
        self.resourceBundle = resourceBundle

        var seededState = document.state
        seededState["$input"] = .object(activationInput)
        self._store = State(
            initialValue: AGUIStateStore(
                initialValues: seededState,
                bindings: document.bindings,
                onJavaScriptLog: onJavaScriptLog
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
        actionRegistry: AGUIActionRegistry? = nil,
        onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)? = nil,
        resourceBundle: Bundle = .main
    ) {
        self.document = document
        self.navigationTitle = navigationTitle
        self.sourceURL = sourceURL
        self.activationInput = activationInput
        self.navigationController = navigationController
        self.actionRegistry = actionRegistry
        self.onJavaScriptLog = onJavaScriptLog
        self.resourceBundle = resourceBundle
        if let onJavaScriptLog {
            store.onJavaScriptLog = onJavaScriptLog
        }
        self._store = State(initialValue: store)
    }

    private var actionContext: AGUIActionExecutionContext {
        AGUIActionExecutionContext(
            document: document,
            sourceURL: sourceURL,
            registry: actionRegistry,
            navigation: navigationController,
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
            content.navigationTitle(store.interpolate(navigationTitle))
        } else {
            content
        }
    }
}
