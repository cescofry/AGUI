import SwiftUI

/// Isolated navigation host for an AGUI mini-app.
/// Owns its own `NavigationStack`, modal presentation, isolated screen state stores, and remote payload loading.
public struct AGUINavigationContainer<RootAccessory: View>: View {
    public let document: AGUIDocument
    public let sourceURL: URL?
    public let activationInput: [String: AGUIValue]
    public let networkController: any AGUINetworkControlling
    public let actionRegistry: AGUIActionRegistry?
    public let onJavaScriptLog: (@Sendable (AGUIJavaScriptLogEntry) -> Void)?
    public let resourceBundle: Bundle
    public let onDismiss: (() -> Void)?
    private let rootAccessory: () -> RootAccessory

    @State private var navigationController: AGUINavigationController

    public init(
        document: AGUIDocument,
        sourceURL: URL? = nil,
        activationInput: [String: AGUIValue] = [:],
        networkController: any AGUINetworkControlling = AGUINetworkController.shared,
        actionRegistry: AGUIActionRegistry? = nil,
        onJavaScriptLog: (@Sendable (AGUIJavaScriptLogEntry) -> Void)? = nil,
        resourceBundle: Bundle = .main,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder rootAccessory: @escaping () -> RootAccessory
    ) {
        self.document = document
        self.sourceURL = sourceURL
        self.activationInput = activationInput
        self.networkController = networkController
        self.actionRegistry = actionRegistry
        self.onJavaScriptLog = onJavaScriptLog
        self.resourceBundle = resourceBundle
        self.onDismiss = onDismiss
        self.rootAccessory = rootAccessory
        self._navigationController = State(
            initialValue: AGUINavigationController(onRootDismiss: onDismiss)
        )
    }

    public var body: some View {
        NavigationStack(path: $navigationController.path) {
            AGUIScreenView(
                document: document,
                titleOverride: nil,
                sourceURL: sourceURL,
                activationInput: activationInput,
                navigationController: navigationController,
                actionRegistry: actionRegistry,
                onJavaScriptLog: onJavaScriptLog,
                resourceBundle: resourceBundle
            )
            .toolbar {
                if let onDismiss {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") {
                            onDismiss()
                        }
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    rootAccessory()
                }
            }
            .navigationDestination(for: AGUINavigationRoute.self) { route in
                AGUIRouteDestinationView(
                    route: route,
                    navigationController: navigationController,
                    networkController: networkController,
                    actionRegistry: actionRegistry,
                    onJavaScriptLog: onJavaScriptLog,
                    resourceBundle: resourceBundle
                )
            }
        }
        .sheet(item: $navigationController.presentedModal) { modalRoute in
            AGUIModalHostView(
                rootRoute: modalRoute,
                parentController: navigationController,
                networkController: networkController,
                actionRegistry: actionRegistry,
                onJavaScriptLog: onJavaScriptLog,
                resourceBundle: resourceBundle
            )
        }
    }
}

public extension AGUINavigationContainer where RootAccessory == EmptyView {
    init(
        document: AGUIDocument,
        sourceURL: URL? = nil,
        activationInput: [String: AGUIValue] = [:],
        networkController: any AGUINetworkControlling = AGUINetworkController.shared,
        actionRegistry: AGUIActionRegistry? = nil,
        onJavaScriptLog: (@Sendable (AGUIJavaScriptLogEntry) -> Void)? = nil,
        resourceBundle: Bundle = .main,
        onDismiss: (() -> Void)? = nil
    ) {
        self.init(
            document: document,
            sourceURL: sourceURL,
            activationInput: activationInput,
            networkController: networkController,
            actionRegistry: actionRegistry,
            onJavaScriptLog: onJavaScriptLog,
            resourceBundle: resourceBundle,
            onDismiss: onDismiss,
            rootAccessory: { EmptyView() }
        )
    }
}

/// Renders a single screen inside an `AGUINavigationContainer` with isolated state and lifecycle hooks.
struct AGUIScreenView: View {
    let document: AGUIDocument
    let titleOverride: String?
    let sourceURL: URL?
    let activationInput: [String: AGUIValue]
    let navigationController: AGUINavigationController
    let actionRegistry: AGUIActionRegistry?
    let onJavaScriptLog: (@Sendable (AGUIJavaScriptLogEntry) -> Void)?
    let resourceBundle: Bundle

    @State private var store: AGUIStateStore

    init(
        document: AGUIDocument,
        titleOverride: String?,
        sourceURL: URL?,
        activationInput: [String: AGUIValue],
        navigationController: AGUINavigationController,
        actionRegistry: AGUIActionRegistry?,
        onJavaScriptLog: (@Sendable (AGUIJavaScriptLogEntry) -> Void)?,
        resourceBundle: Bundle
    ) {
        self.document = document
        self.titleOverride = titleOverride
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

    private var actionContext: AGUIActionExecutionContext {
        AGUIActionExecutionContext(
            document: document,
            sourceURL: sourceURL,
            registry: actionRegistry,
            navigation: navigationController,
            activationInput: activationInput
        )
    }

    private var resolvedTitle: String {
        store.interpolate(titleOverride ?? document.title)
    }

    var body: some View {
        AGUINodeView(
            node: document.root,
            document: document,
            store: store,
            actionContext: actionContext,
            resourceBundle: resourceBundle
        )
        .navigationTitle(resolvedTitle)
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
    }
}

/// Routes a concrete `AGUINavigationRoute` to the corresponding destination SwiftUI view.
private struct AGUIRouteDestinationView: View {
    let route: AGUINavigationRoute
    let navigationController: AGUINavigationController
    let networkController: any AGUINetworkControlling
    let actionRegistry: AGUIActionRegistry?
    let onJavaScriptLog: (@Sendable (AGUIJavaScriptLogEntry) -> Void)?
    let resourceBundle: Bundle

    var body: some View {
        switch route.destination {
        case .document(let document):
            AGUIScreenView(
                document: document,
                titleOverride: route.title,
                sourceURL: route.sourceURL,
                activationInput: route.input,
                navigationController: navigationController,
                actionRegistry: actionRegistry,
                onJavaScriptLog: onJavaScriptLog,
                resourceBundle: resourceBundle
            )

        case .remotePayload(let request):
            AGUIRemotePayloadView(
                request: request,
                fallbackTitle: route.title,
                activationInput: route.input,
                navigationController: navigationController,
                networkController: networkController,
                actionRegistry: actionRegistry,
                onJavaScriptLog: onJavaScriptLog,
                resourceBundle: resourceBundle
            )

        case .webView(let url):
            AGUIWebDestinationView(
                url: url,
                title: route.title
            )

        case .error(let message):
            VStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.largeTitle)
                    .foregroundStyle(.orange)
                Text("Navigation Error")
                    .font(.headline)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("Go Back") {
                    navigationController.pop()
                }
                .buttonStyle(.borderedProminent)
            }
            .padding(24)
            .navigationTitle(route.title ?? "Error")
        }
    }
}

/// Hosts a modally presented route inside its own dedicated `NavigationStack` and child `AGUINavigationController`.
private struct AGUIModalHostView: View {
    let rootRoute: AGUINavigationRoute
    let networkController: any AGUINetworkControlling
    let actionRegistry: AGUIActionRegistry?
    let onJavaScriptLog: (@Sendable (AGUIJavaScriptLogEntry) -> Void)?
    let resourceBundle: Bundle

    @State private var modalController: AGUINavigationController

    init(
        rootRoute: AGUINavigationRoute,
        parentController: AGUINavigationController,
        networkController: any AGUINetworkControlling,
        actionRegistry: AGUIActionRegistry?,
        onJavaScriptLog: (@Sendable (AGUIJavaScriptLogEntry) -> Void)?,
        resourceBundle: Bundle
    ) {
        self.rootRoute = rootRoute
        self.networkController = networkController
        self.actionRegistry = actionRegistry
        self.onJavaScriptLog = onJavaScriptLog
        self.resourceBundle = resourceBundle
        self._modalController = State(
            initialValue: AGUINavigationController(parent: parentController)
        )
    }

    var body: some View {
        NavigationStack(path: $modalController.path) {
            AGUIRouteDestinationView(
                route: rootRoute,
                navigationController: modalController,
                networkController: networkController,
                actionRegistry: actionRegistry,
                onJavaScriptLog: onJavaScriptLog,
                resourceBundle: resourceBundle
            )
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") {
                        modalController.dismiss()
                    }
                }
            }
            .navigationDestination(for: AGUINavigationRoute.self) { route in
                AGUIRouteDestinationView(
                    route: route,
                    navigationController: modalController,
                    networkController: networkController,
                    actionRegistry: actionRegistry,
                    onJavaScriptLog: onJavaScriptLog,
                    resourceBundle: resourceBundle
                )
            }
        }
        .sheet(item: $modalController.presentedModal) { nestedModal in
            AGUIModalHostView(
                rootRoute: nestedModal,
                parentController: modalController,
                networkController: networkController,
                actionRegistry: actionRegistry,
                onJavaScriptLog: onJavaScriptLog,
                resourceBundle: resourceBundle
            )
        }
    }
}
