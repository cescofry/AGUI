import SwiftUI

/// Top-level SwiftUI view that renders an `AGUIDocument`.
public struct AGUIRootView: View {
    public let document: AGUIDocument
    public let actionRegistry: AGUIActionRegistry?
    public let resourceBundle: Bundle

    @State private var store: AGUIStateStore

    public init(
        document: AGUIDocument,
        actionRegistry: AGUIActionRegistry? = nil,
        resourceBundle: Bundle = .main
    ) {
        self.document = document
        self.actionRegistry = actionRegistry
        self.resourceBundle = resourceBundle
        self._store = State(initialValue: AGUIStateStore(initialValues: document.state))
    }

    public init(
        document: AGUIDocument,
        store: AGUIStateStore,
        actionRegistry: AGUIActionRegistry? = nil,
        resourceBundle: Bundle = .main
    ) {
        self.document = document
        self.actionRegistry = actionRegistry
        self.resourceBundle = resourceBundle
        self._store = State(initialValue: store)
    }

    public var body: some View {
        AGUINodeView(
            node: document.root,
            document: document,
            store: store,
            actionRegistry: actionRegistry,
            resourceBundle: resourceBundle
        )
    }
}
