import Foundation
import Observation
import SwiftUI

/// Load state for a remote AGUI payload destination.
public enum AGUIRemotePayloadLoadState: Equatable {
    case idle
    case loading
    case loaded(AGUIDocument, finalURL: URL?)
    case failed(String)
}

/// Observable loader driving `AGUIRemotePayloadView` so fetch lifecycles can be unit-tested cleanly.
@Observable
public final class AGUIRemotePayloadLoader {
    public private(set) var state: AGUIRemotePayloadLoadState = .idle

    public init() {}

    @MainActor
    public func load(
        request: AGUINetworkRequest,
        using networkController: any AGUINetworkControlling
    ) async {
        state = .loading
        do {
            let response = try await networkController.send(request)
            try Task.checkCancellation()
            let document: AGUIDocument
            do {
                document = try AGUICoder.decode(response.data)
            } catch {
                throw AGUINetworkError.decodingFailed(error.localizedDescription)
            }
            let resolvedURL = response.finalURL ?? (try? request.resolvedURL())
            state = .loaded(document, finalURL: resolvedURL)
        } catch is CancellationError {
            // View dismissed or superseded before load completed; do not surface an error state.
        } catch {
            state = .failed(error.localizedDescription)
        }
    }
}

/// Default waiting indicator displayed immediately while a remote payload is downloaded.
// TODO: Support payload-declared custom waiting preview templates (skeletons / preview nodes)
// plugged into `AGUIRemotePayloadView<LoadingView>`'s generic `loadingView` slot.
public struct AGUIDefaultRemoteLoadingView: View {
    public init() {}

    public var body: some View {
        VStack(spacing: 12) {
            ProgressView()
                .controlSize(.large)
            Text("Loading…")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Destination view pushed or presented immediately when navigating to a remote AGUI payload.
/// Displays `loadingView` right away while fetching via `AGUINetworkControlling`, then mounts the loaded screen.
public struct AGUIRemotePayloadView<LoadingView: View>: View {
    public let request: AGUINetworkRequest
    public let fallbackTitle: String?
    public let activationInput: [String: AGUIValue]
    public let appState: AGUIAppStateStore?
    public let navigationController: AGUINavigationController
    public let networkController: any AGUINetworkControlling
    public let permissionManager: AGUIPermissionManager
    public let blockResolver: AGUIBlockResolver
    public let actionRegistry: AGUIActionRegistry?
    public let onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)?
    public let resourceBundle: Bundle
    private let loadingView: () -> LoadingView

    @State private var loader = AGUIRemotePayloadLoader()
    @State private var reloadToken = UUID()

    public init(
        request: AGUINetworkRequest,
        fallbackTitle: String? = nil,
        activationInput: [String: AGUIValue] = [:],
        appState: AGUIAppStateStore? = nil,
        navigationController: AGUINavigationController,
        networkController: any AGUINetworkControlling = AGUINetworkController.shared,
        permissionManager: AGUIPermissionManager = .shared,
        blockResolver: AGUIBlockResolver = AGUIBlockResolver(),
        actionRegistry: AGUIActionRegistry? = nil,
        onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)? = nil,
        resourceBundle: Bundle = .main,
        @ViewBuilder loadingView: @escaping () -> LoadingView
    ) {
        self.request = request
        self.fallbackTitle = fallbackTitle
        self.activationInput = activationInput
        self.appState = appState
        self.navigationController = navigationController
        self.networkController = networkController
        self.permissionManager = permissionManager
        self.blockResolver = blockResolver
        self.actionRegistry = actionRegistry
        self.onJavaScriptLog = onJavaScriptLog
        self.resourceBundle = resourceBundle
        self.loadingView = loadingView
    }

    public var body: some View {
        Group {
            switch loader.state {
            case .idle, .loading:
                loadingView()
                    .navigationTitle(fallbackTitle ?? "Loading")

            case .loaded(let document, let finalURL):
                AGUIScreenView(
                    document: document,
                    titleOverride: fallbackTitle,
                    sourceURL: finalURL,
                    activationInput: activationInput,
                    appState: appState,
                    navigationController: navigationController,
                    networkController: networkController,
                    permissionManager: permissionManager,
                    blockResolver: blockResolver,
                    actionRegistry: actionRegistry,
                    onJavaScriptLog: onJavaScriptLog,
                    resourceBundle: resourceBundle
                )

            case .failed(let message):
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.icloud")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("Couldn't Load Screen")
                        .font(.headline)
                    Text(message)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Retry") {
                        reloadToken = UUID()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle(fallbackTitle ?? "Error")
            }
        }
        .task(id: reloadToken) {
            await loader.load(request: request, using: networkController)
        }
    }
}

public extension AGUIRemotePayloadView where LoadingView == AGUIDefaultRemoteLoadingView {
    init(
        request: AGUINetworkRequest,
        fallbackTitle: String? = nil,
        activationInput: [String: AGUIValue] = [:],
        appState: AGUIAppStateStore? = nil,
        navigationController: AGUINavigationController,
        networkController: any AGUINetworkControlling = AGUINetworkController.shared,
        permissionManager: AGUIPermissionManager = .shared,
        blockResolver: AGUIBlockResolver = AGUIBlockResolver(),
        actionRegistry: AGUIActionRegistry? = nil,
        onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)? = nil,
        resourceBundle: Bundle = .main
    ) {
        self.init(
            request: request,
            fallbackTitle: fallbackTitle,
            activationInput: activationInput,
            appState: appState,
            navigationController: navigationController,
            networkController: networkController,
            permissionManager: permissionManager,
            blockResolver: blockResolver,
            actionRegistry: actionRegistry,
            onJavaScriptLog: onJavaScriptLog,
            resourceBundle: resourceBundle,
            loadingView: { AGUIDefaultRemoteLoadingView() }
        )
    }
}
