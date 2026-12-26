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

/// Observable loader driving `AGUIRemotePayloadView` so fetch lifecycles, fragment inheritance,
/// and 3-tier zero-wait cache/shell resolution can be unit-tested cleanly.
@Observable
public final class AGUIRemotePayloadLoader {
    public private(set) var state: AGUIRemotePayloadLoadState = .idle

    public init() {}

    /// Decodes a remote HTTP response into an `AGUIDocument`, supporting:
    /// 1. Full standalone `AGUIDocument` JSON (v0.2 / v0.3 / v0.4)
    /// 2. Compact `AGUIScreen` fragment JSON (inheriting `parentDocument` styles, artifacts, blocks, and actions)
    /// 3. `AGUIServerResponse` directive hydrating `screen` or `templateRef` + `state` + `refresh` + `prefetch`
    public static func decodeRemoteDocument(
        from data: Data,
        parentDocument: AGUIDocument?,
        blockCache: AGUIBlockCache = .shared,
        cacheBlockId: String? = nil,
        requestURL: String? = nil,
        etag: String? = nil
    ) throws -> AGUIDocument {
        let decoder = JSONDecoder()

        if let probe = try? decoder.decode(RemotePayloadProbe.self, from: data) {
            // Case A: AGUIServerResponse directive (`aguiResponse` present, or no `root` with `screen`/`templateRef`).
            let looksLikeDirective = probe.aguiResponse != nil
                || (probe.root == nil && (probe.screen != nil || probe.templateRef != nil))

            if looksLikeDirective {
                // TODO: Forward AGUIServerResponse.appState and actions when a remote screen endpoint returns a full directive (see ARCHITECTURE.md §4).
                let directive = try decoder.decode(AGUIServerResponse.self, from: data)
                if var inlineScreen = directive.screen {
                    if let extraState = directive.state {
                        inlineScreen.state.merge(extraState) { _, newer in newer }
                    }
                    if case .set(let policy) = directive.refresh {
                        inlineScreen.refresh = policy
                    }
                    if let prefetch = directive.prefetch, !prefetch.isEmpty {
                        inlineScreen.prefetch.append(contentsOf: prefetch)
                    }
                    if let imports = directive.imports, !imports.isEmpty {
                        inlineScreen.imports.append(contentsOf: imports)
                    }
                    let screenId = directive.screenId ?? cacheBlockId ?? "remote"
                    Self.cacheScreenIfRequested(
                        inlineScreen,
                        rawData: data,
                        cacheBlockId: cacheBlockId,
                        requestURL: requestURL,
                        etag: etag,
                        blockCache: blockCache
                    )
                    return Self.materialize(screen: inlineScreen, screenId: screenId, parentDocument: parentDocument)
                }

                if let templateRef = directive.templateRef, !templateRef.isEmpty,
                   var template = parentDocument?.screens[templateRef] ?? blockCache.cachedScreen(id: templateRef) {
                    if let extraState = directive.state {
                        template.state.merge(extraState) { _, newer in newer }
                    }
                    if case .set(let policy) = directive.refresh {
                        template.refresh = policy
                    }
                    if let prefetch = directive.prefetch, !prefetch.isEmpty {
                        template.prefetch.append(contentsOf: prefetch)
                    }
                    return Self.materialize(
                        screen: template,
                        screenId: directive.screenId ?? templateRef,
                        parentDocument: parentDocument
                    )
                }
            }

            // Case B: Compact AGUIScreen fragment (`root` present, no `schemaVersion` or `id` full-doc metadata).
            if probe.root != nil && probe.schemaVersion == nil && probe.id == nil && parentDocument != nil {
                let fragment = try decoder.decode(AGUIScreen.self, from: data)
                let screenId = cacheBlockId ?? "remote"
                Self.cacheScreenIfRequested(
                    fragment,
                    rawData: data,
                    cacheBlockId: cacheBlockId,
                    requestURL: requestURL,
                    etag: etag,
                    blockCache: blockCache
                )
                return Self.materialize(screen: fragment, screenId: screenId, parentDocument: parentDocument)
            }
        }

        // Case C: Full standalone AGUIDocument (v0.2 / v0.3 / v0.4).
        return try AGUICoder.decode(data)
    }

    @MainActor
    public func load(
        request: AGUINetworkRequest,
        using networkController: any AGUINetworkControlling,
        parentDocument: AGUIDocument? = nil,
        blockCache: AGUIBlockCache = .shared,
        cacheBlockId: String? = nil
    ) async {
        if case .idle = state {
            state = .loading
        }
        do {
            let response = try await networkController.send(request)
            try Task.checkCancellation()
            let resolvedURL = response.finalURL ?? (try? request.resolvedURL())
            let etag = response.headers.first(where: { $0.key.caseInsensitiveCompare("ETag") == .orderedSame })?.value
            let document: AGUIDocument
            do {
                document = try Self.decodeRemoteDocument(
                    from: response.data,
                    parentDocument: parentDocument,
                    blockCache: blockCache,
                    cacheBlockId: cacheBlockId,
                    requestURL: resolvedURL?.absoluteString ?? request.url,
                    etag: etag
                )
            } catch {
                throw AGUINetworkError.decodingFailed(error.localizedDescription)
            }
            state = .loaded(document, finalURL: resolvedURL)
        } catch is CancellationError {
            // View dismissed or superseded before load completed; do not surface an error state.
        } catch {
            // If a warm cached screen is already mounted, keep it visible instead of replacing with an error.
            if case .loaded = state {
                return
            }
            state = .failed(error.localizedDescription)
        }
    }

    private struct RemotePayloadProbe: Decodable {
        let aguiResponse: String?
        let schemaVersion: String?
        let id: String?
        let root: AGUIValue?
        let screen: AGUIValue?
        let templateRef: String?
    }

    private static func materialize(
        screen: AGUIScreen,
        screenId: String,
        parentDocument: AGUIDocument?
    ) -> AGUIDocument {
        if let parentDocument {
            return parentDocument.makeScreenDocument(screen: screen, screenId: screenId)
        }
        return AGUIDocument(
            id: screenId,
            title: screen.title ?? "Screen",
            navigationBarDisplayMode: screen.navigationBarDisplayMode,
            overlayOptions: screen.overlayOptions,
            state: screen.state,
            styles: screen.styles,
            artifacts: screen.artifacts,
            blocks: screen.blocks,
            actions: screen.actions,
            imports: screen.imports,
            prefetch: screen.prefetch,
            refresh: screen.refresh,
            lifecycle: screen.lifecycle,
            bindings: screen.bindings,
            root: screen.root
        )
    }

    private static func cacheScreenIfRequested(
        _ screen: AGUIScreen,
        rawData: Data,
        cacheBlockId: String?,
        requestURL: String?,
        etag: String?,
        blockCache: AGUIBlockCache
    ) {
        guard let cacheBlockId, !cacheBlockId.isEmpty else { return }
        let ref = AGUIBlockReference(
            id: cacheBlockId,
            kind: .screen,
            url: requestURL ?? cacheBlockId
        )
        blockCache.store(payload: .screen(screen), rawData: rawData, for: ref, etag: etag)
    }
}

/// Default waiting indicator displayed when neither a cached block nor a local minimal `shell` is provided.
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
/// Follows the 3-tier Zero-Wait resolution order:
/// 1. Warm `cachedDocument` (0ms native render, optional background hydration)
/// 2. Local/inline `shellDocument` (0ms `$input`-hydrated skeleton shell → smooth crossfade into live view)
/// 3. Fallback `loadingView`
public struct AGUIRemotePayloadView<LoadingView: View>: View {
    public let request: AGUINetworkRequest
    public let fallbackTitle: String?
    public let activationInput: [String: AGUIValue]
    public let shellDocument: AGUIDocument?
    public let cachedDocument: AGUIDocument?
    public let parentDocument: AGUIDocument?
    public let cacheBlockId: String?
    public let appState: AGUIAppStateStore?
    public let navigationController: AGUINavigationController
    public let networkController: any AGUINetworkControlling
    public let permissionManager: AGUIPermissionManager
    public let blockResolver: AGUIBlockResolver
    public let urlOpener: any AGUIURLOpening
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
        shellDocument: AGUIDocument? = nil,
        cachedDocument: AGUIDocument? = nil,
        parentDocument: AGUIDocument? = nil,
        cacheBlockId: String? = nil,
        appState: AGUIAppStateStore? = nil,
        navigationController: AGUINavigationController,
        networkController: any AGUINetworkControlling = AGUINetworkController.shared,
        permissionManager: AGUIPermissionManager = .shared,
        blockResolver: AGUIBlockResolver = AGUIBlockResolver(),
        urlOpener: any AGUIURLOpening = AGUIURLOpener.shared,
        actionRegistry: AGUIActionRegistry? = nil,
        onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)? = nil,
        resourceBundle: Bundle = .main,
        @ViewBuilder loadingView: @escaping () -> LoadingView
    ) {
        self.request = request
        self.fallbackTitle = fallbackTitle
        self.activationInput = activationInput
        self.shellDocument = shellDocument
        self.cachedDocument = cachedDocument
        self.parentDocument = parentDocument
        self.cacheBlockId = cacheBlockId
        self.appState = appState
        self.navigationController = navigationController
        self.networkController = networkController
        self.permissionManager = permissionManager
        self.blockResolver = blockResolver
        self.urlOpener = urlOpener
        self.actionRegistry = actionRegistry
        self.onJavaScriptLog = onJavaScriptLog
        self.resourceBundle = resourceBundle
        self.loadingView = loadingView
    }

    private var isLoaded: Bool {
        if case .loaded = loader.state { return true }
        return false
    }

    public var body: some View {
        Group {
            switch loader.state {
            case .idle, .loading:
                if let cachedDocument {
                    // Tier 1: Warm pre-cached screen renders at 0ms.
                    AGUIScreenView(
                        document: cachedDocument,
                        titleOverride: fallbackTitle,
                        sourceURL: try? request.resolvedURL(),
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
                    .transition(.opacity)
                } else if let shellDocument {
                    // Tier 2: Instant `$input`-hydrated minimal shell renders at 0ms.
                    AGUIScreenView(
                        document: shellDocument,
                        titleOverride: fallbackTitle,
                        sourceURL: try? request.resolvedURL(),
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
                    .transition(.opacity)
                } else {
                    // Tier 3: Default fallback loader.
                    loadingView()
                        .navigationTitle(fallbackTitle ?? "Loading")
                }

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
                    urlOpener: urlOpener,
                    actionRegistry: actionRegistry,
                    onJavaScriptLog: onJavaScriptLog,
                    resourceBundle: resourceBundle
                )
                .id(document.id + (finalURL?.absoluteString ?? ""))
                .transition(.opacity)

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
        .animation(.easeInOut(duration: 0.22), value: isLoaded)
        .task(id: reloadToken) {
            await loader.load(
                request: request,
                using: networkController,
                parentDocument: parentDocument,
                blockCache: blockResolver.cache,
                cacheBlockId: cacheBlockId
            )
        }
    }
}

public extension AGUIRemotePayloadView where LoadingView == AGUIDefaultRemoteLoadingView {
    init(
        request: AGUINetworkRequest,
        fallbackTitle: String? = nil,
        activationInput: [String: AGUIValue] = [:],
        shellDocument: AGUIDocument? = nil,
        cachedDocument: AGUIDocument? = nil,
        parentDocument: AGUIDocument? = nil,
        cacheBlockId: String? = nil,
        appState: AGUIAppStateStore? = nil,
        navigationController: AGUINavigationController,
        networkController: any AGUINetworkControlling = AGUINetworkController.shared,
        permissionManager: AGUIPermissionManager = .shared,
        blockResolver: AGUIBlockResolver = AGUIBlockResolver(),
        urlOpener: any AGUIURLOpening = AGUIURLOpener.shared,
        actionRegistry: AGUIActionRegistry? = nil,
        onJavaScriptLog: ((AGUIJavaScriptLogEntry) -> Void)? = nil,
        resourceBundle: Bundle = .main
    ) {
        self.init(
            request: request,
            fallbackTitle: fallbackTitle,
            activationInput: activationInput,
            shellDocument: shellDocument,
            cachedDocument: cachedDocument,
            parentDocument: parentDocument,
            cacheBlockId: cacheBlockId,
            appState: appState,
            navigationController: navigationController,
            networkController: networkController,
            permissionManager: permissionManager,
            blockResolver: blockResolver,
            urlOpener: urlOpener,
            actionRegistry: actionRegistry,
            onJavaScriptLog: onJavaScriptLog,
            resourceBundle: resourceBundle,
            loadingView: { AGUIDefaultRemoteLoadingView() }
        )
    }
}
