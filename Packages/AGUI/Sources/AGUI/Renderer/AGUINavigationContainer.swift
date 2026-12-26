import SwiftUI

/// Isolated navigation host for an AGUI mini-app.
/// Owns its own `NavigationStack`, modal presentation, isolated screen state stores, and remote payload loading.
public struct AGUINavigationContainer<RootAccessory: View>: View {
    public let document: AGUIDocument
    public let sourceURL: URL?
    public let activationInput: [String: AGUIValue]
    public let networkController: any AGUINetworkControlling
    public let permissionManager: AGUIPermissionManager
    public let blockResolver: AGUIBlockResolver
    public let urlOpener: any AGUIURLOpening
    public let actionRegistry: AGUIActionRegistry?
    public let onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)?
    public let resourceBundle: Bundle
    public let onDismiss: (() -> Void)?
    private let rootAccessory: () -> RootAccessory

    @State private var navigationController: AGUINavigationController
    @State private var appStateStore: AGUIAppStateStore
    @State private var effectiveNetworkController: any AGUINetworkControlling
    @Namespace private var matchedNamespace

    public init(
        document: AGUIDocument,
        sourceURL: URL? = nil,
        activationInput: [String: AGUIValue] = [:],
        networkController: any AGUINetworkControlling = AGUINetworkController.shared,
        permissionManager: AGUIPermissionManager = .shared,
        blockResolver: AGUIBlockResolver = AGUIBlockResolver(),
        urlOpener: any AGUIURLOpening = AGUIURLOpener.shared,
        actionRegistry: AGUIActionRegistry? = nil,
        onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)? = nil,
        resourceBundle: Bundle = .main,
        onDismiss: (() -> Void)? = nil,
        @ViewBuilder rootAccessory: @escaping () -> RootAccessory
    ) {
        self.document = document
        self.sourceURL = sourceURL
        self.activationInput = activationInput
        self.networkController = networkController
        self.permissionManager = permissionManager
        self.blockResolver = blockResolver
        self.urlOpener = urlOpener
        self.actionRegistry = actionRegistry
        self.onJavaScriptLog = onJavaScriptLog
        self.resourceBundle = resourceBundle
        self.onDismiss = onDismiss
        self.rootAccessory = rootAccessory
        self._navigationController = State(
            initialValue: AGUINavigationController(onRootDismiss: onDismiss)
        )
        self._appStateStore = State(
            initialValue: AGUIAppStateStore(document: document)
        )
        self._effectiveNetworkController = State(
            initialValue: AGUIDomainGuardNetworkController.wrapIfNeeded(
                document: document,
                wrapped: AGUIMockServiceNetworkController.wrapIfNeeded(
                    document: document,
                    fallback: networkController
                )
            )
        )
    }

    private var activePermissionPrompt: AGUIPermissionPromptRequest? {
        guard let prompt = permissionManager.pendingPrompt,
              prompt.appId == AGUIPermissionManager.normalizeAppId(document.id) else {
            return nil
        }
        return prompt
    }

    private var claimedMatchedIDs: Set<String> {
        guard let topOverlay = navigationController.overlayStack.last,
              case .document(let doc) = topOverlay.destination else {
            return []
        }
        return doc.root.collectMatchedGeometryIDs()
    }

    public var body: some View {
        ZStack {
            NavigationStack(path: $navigationController.path) {
                AGUIScreenView(
                    document: document,
                    titleOverride: nil,
                    sourceURL: sourceURL,
                    activationInput: activationInput,
                    appState: appStateStore,
                    navigationController: navigationController,
                    networkController: effectiveNetworkController,
                    permissionManager: permissionManager,
                    blockResolver: blockResolver,
                    urlOpener: urlOpener,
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
                    #if os(iOS)
                    ToolbarItemGroup(placement: .keyboard) {
                        Spacer()
                        Button("Done") {
                            AGUIKeyboard.dismiss()
                        }
                    }
                    #endif
                }
                .modifier(HiddenRootHostBarModifier(
                    isHiddenBar: document.navigationBarDisplayMode == .hidden,
                    onDismiss: onDismiss,
                    rootAccessory: rootAccessory
                ))
                .navigationDestination(for: AGUINavigationRoute.self) { route in
                    AGUIRouteDestinationView(
                        route: route,
                        appState: appStateStore,
                        navigationController: navigationController,
                        networkController: effectiveNetworkController,
                        permissionManager: permissionManager,
                        blockResolver: blockResolver,
                        urlOpener: urlOpener,
                        actionRegistry: actionRegistry,
                        onJavaScriptLog: onJavaScriptLog,
                        resourceBundle: resourceBundle
                    )
                }
            }
            .environment(\.aguiMatchedNamespace, matchedNamespace)
            .environment(\.aguiClaimedMatchedIDs, claimedMatchedIDs)
            .environment(\.aguiIsTopOverlayLayer, false)

            ForEach(Array(navigationController.overlayStack.enumerated()), id: \.element.id) { index, overlayRoute in
                let options = overlayOptions(for: overlayRoute)
                let isTop = (index == navigationController.overlayStack.count - 1)

                ZStack {
                    if let dimming = options?.backdropDimming, dimming > 0 {
                        Color.black.opacity(min(max(dimming, 0), 0.9))
                            .ignoresSafeArea()
                            .onTapGesture {
                                if options?.dismissOnBackdropTap == true {
                                    navigationController.dismissOverlay()
                                }
                            }
                    }

                    AGUIRouteDestinationView(
                        route: overlayRoute,
                        appState: appStateStore,
                        navigationController: navigationController,
                        networkController: effectiveNetworkController,
                        permissionManager: permissionManager,
                        blockResolver: blockResolver,
                        urlOpener: urlOpener,
                        actionRegistry: actionRegistry,
                        onJavaScriptLog: onJavaScriptLog,
                        resourceBundle: resourceBundle
                    )
                }
                .environment(\.aguiMatchedNamespace, matchedNamespace)
                .environment(\.aguiClaimedMatchedIDs, claimedMatchedIDs)
                .environment(\.aguiIsTopOverlayLayer, isTop)
                .transition(options?.transition?.swiftUITransition ?? .opacity)
                .zIndex(Double(index + 1))
            }
        }
        .modifier(AGUIFeedbackPresenterModifier(navigationController: navigationController))
        .sheet(item: $navigationController.presentedModal) { modalRoute in
            AGUIModalHostView(
                rootRoute: modalRoute,
                appState: appStateStore,
                parentController: navigationController,
                networkController: effectiveNetworkController,
                permissionManager: permissionManager,
                blockResolver: blockResolver,
                urlOpener: urlOpener,
                actionRegistry: actionRegistry,
                onJavaScriptLog: onJavaScriptLog,
                resourceBundle: resourceBundle
            )
        }
        .alert(
            activePermissionPrompt.map { "Allow \"\($0.appTitle)\" to access \($0.permission.displayTitle)?" } ?? "Permission Request",
            isPresented: Binding(
                get: { activePermissionPrompt != nil },
                set: { isPresented in
                    if !isPresented, activePermissionPrompt != nil {
                        permissionManager.resolvePendingPrompt(allow: false)
                    }
                }
            )
        ) {
            Button("Don't Allow", role: .cancel) {
                permissionManager.resolvePendingPrompt(allow: false)
            }
            Button("Allow") {
                permissionManager.resolvePendingPrompt(allow: true)
            }
        } message: {
            Text(activePermissionPrompt?.purpose ?? "")
        }
    }

    private func overlayOptions(for route: AGUINavigationRoute) -> AGUIOverlayOptions? {
        if case .document(let doc) = route.destination {
            return doc.overlayOptions
        }
        return nil
    }
}

public extension AGUINavigationContainer where RootAccessory == EmptyView {
    init(
        document: AGUIDocument,
        sourceURL: URL? = nil,
        activationInput: [String: AGUIValue] = [:],
        networkController: any AGUINetworkControlling = AGUINetworkController.shared,
        permissionManager: AGUIPermissionManager = .shared,
        blockResolver: AGUIBlockResolver = AGUIBlockResolver(),
        urlOpener: any AGUIURLOpening = AGUIURLOpener.shared,
        actionRegistry: AGUIActionRegistry? = nil,
        onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)? = nil,
        resourceBundle: Bundle = .main,
        onDismiss: (() -> Void)? = nil
    ) {
        self.init(
            document: document,
            sourceURL: sourceURL,
            activationInput: activationInput,
            networkController: networkController,
            permissionManager: permissionManager,
            blockResolver: blockResolver,
            urlOpener: urlOpener,
            actionRegistry: actionRegistry,
            onJavaScriptLog: onJavaScriptLog,
            resourceBundle: resourceBundle,
            onDismiss: onDismiss,
            rootAccessory: { EmptyView() }
        )
    }
}

/// Renders a single screen inside an `AGUINavigationContainer` by delegating to `AGUIRootView` with a resolved title.
struct AGUIScreenView: View {
    let document: AGUIDocument
    let titleOverride: String?
    let sourceURL: URL?
    let activationInput: [String: AGUIValue]
    let appState: AGUIAppStateStore?
    let navigationController: AGUINavigationController
    let networkController: any AGUINetworkControlling
    let permissionManager: AGUIPermissionManager
    let blockResolver: AGUIBlockResolver
    let urlOpener: any AGUIURLOpening
    let actionRegistry: AGUIActionRegistry?
    let onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)?
    let resourceBundle: Bundle

    var body: some View {
        AGUIRootView(
            document: document,
            navigationTitle: titleOverride ?? document.title,
            sourceURL: sourceURL,
            activationInput: activationInput,
            appState: appState,
            navigationController: navigationController,
            networkController: networkController,
            permissionManager: permissionManager,
            blockResolver: blockResolver,
            urlOpener: urlOpener,
            actionRegistry: actionRegistry,
            onJavaScriptLog: onJavaScriptLog,
            resourceBundle: resourceBundle
        )
    }
}

/// Routes a concrete `AGUINavigationRoute` to the corresponding destination SwiftUI view.
private struct AGUIRouteDestinationView: View {
    let route: AGUINavigationRoute
    let appState: AGUIAppStateStore
    let navigationController: AGUINavigationController
    let networkController: any AGUINetworkControlling
    let permissionManager: AGUIPermissionManager
    let blockResolver: AGUIBlockResolver
    let urlOpener: any AGUIURLOpening
    let actionRegistry: AGUIActionRegistry?
    let onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)?
    let resourceBundle: Bundle

    var body: some View {
        switch route.destination {
        case .document(let document):
            AGUIScreenView(
                document: document,
                titleOverride: route.title,
                sourceURL: route.sourceURL,
                activationInput: route.input,
                appState: appState,
                navigationController: navigationController,
                networkController: networkController,
                permissionManager: permissionManager,
                blockResolver: blockResolver,
                urlOpener: urlOpener,
                actionRegistry: actionRegistry,
                onJavaScriptLog: onJavaScriptLog,
                resourceBundle: resourceBundle
            )

        case .remotePayload(let request):
            AGUIRemotePayloadView(
                request: request,
                fallbackTitle: route.title,
                activationInput: route.input,
                shellDocument: route.shellDocument,
                cachedDocument: route.cachedDocument,
                parentDocument: route.parentDocument,
                cacheBlockId: route.cacheBlockId,
                appState: appState,
                navigationController: navigationController,
                networkController: networkController,
                permissionManager: permissionManager,
                blockResolver: blockResolver,
                urlOpener: urlOpener,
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
    let appState: AGUIAppStateStore
    let networkController: any AGUINetworkControlling
    let permissionManager: AGUIPermissionManager
    let blockResolver: AGUIBlockResolver
    let urlOpener: any AGUIURLOpening
    let actionRegistry: AGUIActionRegistry?
    let onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)?
    let resourceBundle: Bundle

    @State private var modalController: AGUINavigationController

    init(
        rootRoute: AGUINavigationRoute,
        appState: AGUIAppStateStore,
        parentController: AGUINavigationController,
        networkController: any AGUINetworkControlling,
        permissionManager: AGUIPermissionManager,
        blockResolver: AGUIBlockResolver = AGUIBlockResolver(),
        urlOpener: any AGUIURLOpening = AGUIURLOpener.shared,
        actionRegistry: AGUIActionRegistry?,
        onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)?,
        resourceBundle: Bundle
    ) {
        self.rootRoute = rootRoute
        self.appState = appState
        self.networkController = networkController
        self.permissionManager = permissionManager
        self.blockResolver = blockResolver
        self.urlOpener = urlOpener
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
                appState: appState,
                navigationController: modalController,
                networkController: networkController,
                permissionManager: permissionManager,
                blockResolver: blockResolver,
                urlOpener: urlOpener,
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
                #if os(iOS)
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        AGUIKeyboard.dismiss()
                    }
                }
                #endif
            }
            .navigationDestination(for: AGUINavigationRoute.self) { route in
                AGUIRouteDestinationView(
                    route: route,
                    appState: appState,
                    navigationController: modalController,
                    networkController: networkController,
                    permissionManager: permissionManager,
                    blockResolver: blockResolver,
                    urlOpener: urlOpener,
                    actionRegistry: actionRegistry,
                    onJavaScriptLog: onJavaScriptLog,
                    resourceBundle: resourceBundle
                )
            }
        }
        .sheet(item: $modalController.presentedModal) { nestedModal in
            AGUIModalHostView(
                rootRoute: nestedModal,
                appState: appState,
                parentController: modalController,
                networkController: networkController,
                permissionManager: permissionManager,
                blockResolver: blockResolver,
                urlOpener: urlOpener,
                actionRegistry: actionRegistry,
                onJavaScriptLog: onJavaScriptLog,
                resourceBundle: resourceBundle
            )
        }
        .modifier(AGUIFeedbackPresenterModifier(navigationController: modalController))
    }
}

private struct AGUIFeedbackPresenterModifier: ViewModifier {
    let navigationController: AGUINavigationController

    func body(content: Content) -> some View {
        ZStack {
            content
            if let toast = navigationController.activeToast {
                VStack {
                    Spacer()
                    AGUIToastBannerView(toast: toast) {
                        navigationController.dismissToast()
                    }
                    .padding(.horizontal, 16)
                    .padding(.bottom, 20)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(1000)
            }
        }
        .animation(.snappy(duration: 0.25), value: navigationController.activeToast?.id)
        .alert(
            navigationController.activeAlert?.title ?? "",
            isPresented: Binding(
                get: {
                    if let alert = navigationController.activeAlert {
                        return !alert.isConfirmationDialog
                    }
                    return false
                },
                set: { isPresented in
                    if !isPresented {
                        navigationController.dismissAlert()
                    }
                }
            )
        ) {
            if let alert = navigationController.activeAlert, !alert.isConfirmationDialog {
                ForEach(Array(alert.buttons.enumerated()), id: \.offset) { _, button in
                    Button(button.label, role: button.role?.swiftUIRole) {
                        navigationController.triggerAlertButton(button)
                    }
                }
            }
        } message: {
            if let message = navigationController.activeAlert?.message, !message.isEmpty {
                Text(message)
            }
        }
        .confirmationDialog(
            navigationController.activeAlert?.title ?? "",
            isPresented: Binding(
                get: { navigationController.activeAlert?.isConfirmationDialog == true },
                set: { isPresented in
                    if !isPresented {
                        navigationController.dismissAlert()
                    }
                }
            ),
            titleVisibility: .visible
        ) {
            if let alert = navigationController.activeAlert, alert.isConfirmationDialog {
                ForEach(Array(alert.buttons.enumerated()), id: \.offset) { _, button in
                    Button(button.label, role: button.role?.swiftUIRole) {
                        navigationController.triggerAlertButton(button)
                    }
                }
            }
        } message: {
            if let message = navigationController.activeAlert?.message, !message.isEmpty {
                Text(message)
            }
        }
    }
}

private struct HiddenRootHostBarModifier<RootAccessory: View>: ViewModifier {
    let isHiddenBar: Bool
    let onDismiss: (() -> Void)?
    let rootAccessory: () -> RootAccessory

    @ViewBuilder
    func body(content: Content) -> some View {
        #if os(iOS)
        if isHiddenBar, let onDismiss {
            content
                .safeAreaInset(edge: .top, spacing: 0) {
                    HStack(spacing: 12) {
                        Button {
                            onDismiss()
                        } label: {
                            Label("Close", systemImage: "xmark")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(.ultraThinMaterial, in: Capsule())
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        rootAccessory()
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                }
        } else {
            content
        }
        #else
        content
        #endif
    }
}

private struct AGUIToastBannerView: View {
    let toast: AGUIToastMessage
    let onDismiss: () -> Void

    private var iconName: String {
        switch toast.style {
        case .info: return "info.circle.fill"
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        }
    }

    private var tintColor: Color {
        switch toast.style {
        case .info: return .blue
        case .success: return .green
        case .warning: return .orange
        case .error: return .red
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: iconName)
                .foregroundStyle(tintColor)
                .font(.body.weight(.semibold))
            Text(toast.message)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white)
                .multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color.black.opacity(0.86), in: Capsule())
        .shadow(color: Color.black.opacity(0.22), radius: 10, x: 0, y: 4)
        .onTapGesture {
            onDismiss()
        }
    }
}
