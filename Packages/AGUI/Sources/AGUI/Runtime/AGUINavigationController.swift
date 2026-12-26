import Foundation
import Observation
import SwiftUI

/// Resolved runtime destination managed by `AGUINavigationController`.
public enum AGUIRouteDestination: Equatable, Sendable {
    case document(AGUIDocument)
    case remotePayload(AGUINetworkRequest)
    case webView(URL)
    case error(String)
}

/// A unique navigation stack or modal route entry.
public struct AGUINavigationRoute: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let destination: AGUIRouteDestination
    public let title: String?
    public let input: [String: AGUIValue]
    public let sourceURL: URL?
    public let shellDocument: AGUIDocument?
    public let cachedDocument: AGUIDocument?
    public let parentDocument: AGUIDocument?
    public let cacheBlockId: String?

    public init(
        id: UUID = UUID(),
        destination: AGUIRouteDestination,
        title: String? = nil,
        input: [String: AGUIValue] = [:],
        sourceURL: URL? = nil,
        shellDocument: AGUIDocument? = nil,
        cachedDocument: AGUIDocument? = nil,
        parentDocument: AGUIDocument? = nil,
        cacheBlockId: String? = nil
    ) {
        self.id = id
        self.destination = destination
        self.title = title
        self.input = input
        self.sourceURL = sourceURL
        self.shellDocument = shellDocument
        self.cachedDocument = cachedDocument
        self.parentDocument = parentDocument
        self.cacheBlockId = cacheBlockId
    }

    public static func == (lhs: AGUINavigationRoute, rhs: AGUINavigationRoute) -> Bool {
        lhs.id == rhs.id
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// Execution context passed when running actions against an `AGUIStateStore`.
public struct AGUIActionExecutionContext {
    public var document: AGUIDocument?
    public var sourceURL: URL?
    public var registry: AGUIActionRegistry?
    public var navigation: AGUINavigationController?
    public var networkController: (any AGUINetworkControlling)?
    public var permissionManager: AGUIPermissionManager?
    public var blockResolver: AGUIBlockResolver?
    public var secureStore: AGUISecureStore?
    public var urlOpener: (any AGUIURLOpening)?
    public var activationInput: [String: AGUIValue]
    public var scope: AGUIEvaluationScope
    public var macroDepth: Int

    public init(
        document: AGUIDocument? = nil,
        sourceURL: URL? = nil,
        registry: AGUIActionRegistry? = nil,
        navigation: AGUINavigationController? = nil,
        networkController: (any AGUINetworkControlling)? = nil,
        permissionManager: AGUIPermissionManager? = nil,
        blockResolver: AGUIBlockResolver? = nil,
        secureStore: AGUISecureStore? = nil,
        urlOpener: (any AGUIURLOpening)? = nil,
        activationInput: [String: AGUIValue] = [:],
        scope: AGUIEvaluationScope = .empty,
        macroDepth: Int = 0
    ) {
        self.document = document
        self.sourceURL = sourceURL
        self.registry = registry
        self.navigation = navigation
        self.networkController = networkController
        self.permissionManager = permissionManager
        self.blockResolver = blockResolver
        self.secureStore = secureStore
        self.urlOpener = urlOpener
        self.activationInput = activationInput
        self.scope = scope
        self.macroDepth = macroDepth
    }
}

/// Observable navigation controller managing an isolated push stack and modal slot for an AGUI mini-app or modal.
@Observable
public final class AGUINavigationController {
    public var path: [AGUINavigationRoute] = []
    public var presentedModal: AGUINavigationRoute?
    public var overlayStack: [AGUINavigationRoute] = []
    public var activeToast: AGUIToastMessage?
    public var activeAlert: AGUIAlertPresentation?

    @ObservationIgnored public private(set) var activeAlertHandler: ((AGUIAlertButton) -> Void)?
    @ObservationIgnored private var toastDismissTask: Task<Void, Never>?

    public weak var parent: AGUINavigationController?
    public let onRootDismiss: (() -> Void)?

    public init(
        parent: AGUINavigationController? = nil,
        onRootDismiss: (() -> Void)? = nil
    ) {
        self.parent = parent
        self.onRootDismiss = onRootDismiss
    }

    public func push(_ route: AGUINavigationRoute) {
        AGUIKeyboard.dismiss()
        if !overlayStack.isEmpty {
            withAnimation(.easeOut(duration: 0.22)) {
                overlayStack.removeAll()
            }
        }
        path.append(route)
    }

    public func presentModal(_ route: AGUINavigationRoute) {
        AGUIKeyboard.dismiss()
        presentedModal = route
    }

    public func presentOverlay(_ route: AGUINavigationRoute) {
        AGUIKeyboard.dismiss()
        let animation = Self.overlayAnimation(for: route)
        withAnimation(animation) {
            overlayStack.append(route)
        }
    }

    public func dismissOverlay() {
        guard let top = overlayStack.last else { return }
        let animation = Self.overlayAnimation(for: top)
        withAnimation(animation) {
            _ = overlayStack.removeLast()
        }
    }

    public func pop() {
        AGUIKeyboard.dismiss()
        if !overlayStack.isEmpty {
            dismissOverlay()
        } else if !path.isEmpty {
            path.removeLast()
        } else if let parent {
            parent.dismissModal()
        }
    }

    public func popToRoot() {
        if !overlayStack.isEmpty {
            let animation = overlayStack.last.map(Self.overlayAnimation(for:)) ?? AGUIAnimation(type: .spring).swiftUIAnimation
            withAnimation(animation) {
                overlayStack.removeAll()
            }
        }
        presentedModal = nil
        path.removeAll()
    }

    public func dismissModal() {
        presentedModal = nil
    }

    public func showToast(_ toast: AGUIToastMessage) {
        toastDismissTask?.cancel()
        activeToast = toast
        guard toast.duration > 0 else { return }
        let toastId = toast.id
        let nanos = UInt64(toast.duration * 1_000_000_000)
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled, let self, self.activeToast?.id == toastId else { return }
            self.activeToast = nil
        }
    }

    public func dismissToast() {
        toastDismissTask?.cancel()
        toastDismissTask = nil
        activeToast = nil
    }

    public func presentAlert(
        _ alert: AGUIAlertPresentation,
        store: AGUIStateStore,
        context: AGUIActionExecutionContext
    ) {
        activeAlertHandler = { [weak store] button in
            guard !button.actions.isEmpty else { return }
            store?.execute(button.actions, context: context)
        }
        activeAlert = alert
    }

    public func triggerAlertButton(_ button: AGUIAlertButton) {
        let handler = activeAlertHandler
        activeAlert = nil
        activeAlertHandler = nil
        handler?(button)
    }

    public func dismissAlert() {
        activeAlert = nil
        activeAlertHandler = nil
    }

    public func dismiss() {
        AGUIKeyboard.dismiss()
        if !overlayStack.isEmpty {
            dismissOverlay()
        } else if presentedModal != nil {
            presentedModal = nil
        } else if let parent {
            parent.dismissModal()
        } else if !path.isEmpty {
            path.removeLast()
        } else {
            onRootDismiss?()
        }
    }

    private static func overlayAnimation(for route: AGUINavigationRoute) -> Animation {
        if case .document(let doc) = route.destination,
           let anim = doc.overlayOptions?.animation {
            return anim.swiftUIAnimation
        }
        return AGUIAnimation(type: .spring).swiftUIAnimation
    }

    /// Resolves a declarative navigation action against the current document and state store and performs it immediately.
    @discardableResult
    public func navigate(
        presentation: AGUINavigationPresentation,
        destination: AGUINavigationDestination,
        data: AGUINavigationData?,
        fromDocument document: AGUIDocument?,
        store: AGUIStateStore,
        sourceURL: URL?,
        scope: AGUIEvaluationScope = .empty,
        blockCache: AGUIBlockCache = .shared
    ) -> AGUINavigationRoute {
        let resolvedInput = data?.resolve(from: store, scope: scope) ?? [:]
        let route = Self.makeRoute(
            destination: destination,
            input: resolvedInput,
            fromDocument: document,
            store: store,
            sourceURL: sourceURL,
            scope: scope,
            blockCache: blockCache
        )

        switch presentation {
        case .push:
            push(route)
        case .modal:
            presentModal(route)
        case .overlay:
            presentOverlay(route)
        }
        return route
    }

    /// Resolves a declarative `AGUINavigationDestination` into a concrete `AGUINavigationRoute`.
    public static func makeRoute(
        destination: AGUINavigationDestination,
        input: [String: AGUIValue],
        fromDocument document: AGUIDocument?,
        store: AGUIStateStore,
        sourceURL: URL?,
        scope: AGUIEvaluationScope = .empty,
        blockCache: AGUIBlockCache = .shared
    ) -> AGUINavigationRoute {
        switch destination {
        case .screen(let screenId, let titleOverride):
            if let screenDoc = document?.makeScreenDocument(screenId: screenId) {
                let resolvedTitle = titleOverride.map { store.interpolate($0, scope: scope) } ?? screenDoc.title
                return AGUINavigationRoute(
                    destination: .document(screenDoc),
                    title: resolvedTitle,
                    input: input,
                    sourceURL: sourceURL
                )
            } else if let cachedScreen = blockCache.cachedScreen(id: screenId), let document {
                let screenDoc = document.makeScreenDocument(screen: cachedScreen, screenId: screenId)
                let resolvedTitle = titleOverride.map { store.interpolate($0, scope: scope) } ?? screenDoc.title
                return AGUINavigationRoute(
                    destination: .document(screenDoc),
                    title: resolvedTitle,
                    input: input,
                    sourceURL: sourceURL
                )
            } else {
                return AGUINavigationRoute(
                    destination: .error("Screen '\(screenId)' was not found in this payload."),
                    title: titleOverride.map { store.interpolate($0, scope: scope) } ?? "Navigation Error",
                    input: input,
                    sourceURL: sourceURL
                )
            }

        case .inlineScreen(let screen, let screenId, let titleOverride):
            let resolvedId = screenId ?? "inline"
            let screenDoc: AGUIDocument
            if let document {
                screenDoc = document.makeScreenDocument(screen: screen, screenId: resolvedId)
            } else {
                screenDoc = AGUIDocument(
                    id: resolvedId,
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
            let resolvedTitle = titleOverride.map { store.interpolate($0, scope: scope) } ?? screenDoc.title
            return AGUINavigationRoute(
                destination: .document(screenDoc),
                title: resolvedTitle,
                input: input,
                sourceURL: sourceURL
            )

        case .remotePayload(let rawURL, let method, let headers, let encoding, let title, let shell, let cacheBlockId):
            let interpolatedURL = store.interpolate(rawURL, scope: scope).trimmingCharacters(in: .whitespacesAndNewlines)
            var resolvedHeaders: [String: String] = [:]
            if let headers {
                for (key, value) in headers {
                    resolvedHeaders[key] = store.interpolate(value, scope: scope)
                }
            }
            if let cachedHeader = blockCache.cachedBlocksHeaderValue(),
               !resolvedHeaders.keys.contains(where: { $0.caseInsensitiveCompare(AGUIBlockCache.cachedBlocksHeaderName) == .orderedSame }) {
                resolvedHeaders[AGUIBlockCache.cachedBlocksHeaderName] = cachedHeader
            }
            let request = AGUINetworkRequest(
                url: interpolatedURL,
                baseURL: sourceURL,
                method: method ?? .get,
                headers: resolvedHeaders,
                parameters: input,
                encoding: encoding ?? .automatic
            )
            let resolvedTitle = title.map { store.interpolate($0, scope: scope) }

            // Tier 1: Zero-wait warm screen hit from AGUIBlockCache (if `cacheBlockId` is declared).
            let cachedDoc: AGUIDocument?
            if let cacheBlockId, !cacheBlockId.isEmpty,
               let warmScreen = blockCache.cachedScreen(id: cacheBlockId),
               let document {
                cachedDoc = document.makeScreenDocument(screen: warmScreen, screenId: cacheBlockId)
            } else {
                cachedDoc = nil
            }

            // Tier 2: Zero-wait local/inline minimal shell (rendered on frame 0 if cache misses).
            let shellDoc = Self.resolveShellDocument(
                shell: shell,
                title: resolvedTitle,
                fromDocument: document,
                blockCache: blockCache
            )

            return AGUINavigationRoute(
                destination: .remotePayload(request),
                title: resolvedTitle,
                input: input,
                sourceURL: try? request.resolvedURL(),
                shellDocument: shellDoc,
                cachedDocument: cachedDoc,
                parentDocument: document,
                cacheBlockId: cacheBlockId
            )

        case .webView(let rawURL, let title):
            let interpolatedURL = store.interpolate(rawURL, scope: scope).trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedTitle = title.map { store.interpolate($0, scope: scope) }
            do {
                let request = AGUINetworkRequest(
                    url: interpolatedURL,
                    baseURL: sourceURL,
                    method: .get,
                    parameters: input,
                    encoding: .query
                )
                let built = try request.buildURLRequest()
                guard let url = built.url else {
                    return AGUINavigationRoute(
                        destination: .error("Invalid WebView URL: '\(interpolatedURL)'."),
                        title: resolvedTitle ?? "Web Error",
                        input: input,
                        sourceURL: sourceURL
                    )
                }
                return AGUINavigationRoute(
                    destination: .webView(url),
                    title: resolvedTitle,
                    input: input,
                    sourceURL: url
                )
            } catch {
                return AGUINavigationRoute(
                    destination: .error(error.localizedDescription),
                    title: resolvedTitle ?? "Web Error",
                    input: input,
                    sourceURL: sourceURL
                )
            }

        case .unknown(let type):
            return AGUINavigationRoute(
                destination: .error("Unsupported navigation destination type '\(type)'."),
                title: "Navigation Error",
                input: input,
                sourceURL: sourceURL
            )
        }
    }

    /// Materializes a zero-wait minimal shell `AGUIDocument` from a local screen ID, cached screen block, or inline node tree.
    public static func resolveShellDocument(
        shell: AGUIShellSpecification?,
        title: String? = nil,
        fromDocument document: AGUIDocument?,
        blockCache: AGUIBlockCache = .shared
    ) -> AGUIDocument? {
        guard let shell else { return nil }
        switch shell {
        case .screenId(let screenId):
            if let local = document?.makeScreenDocument(screenId: screenId) {
                return local
            }
            if let cached = blockCache.cachedScreen(id: screenId) {
                if let document {
                    return document.makeScreenDocument(screen: cached, screenId: screenId)
                }
                return AGUIDocument(
                    id: screenId,
                    title: title ?? cached.title ?? "Loading",
                    state: cached.state,
                    styles: cached.styles,
                    artifacts: cached.artifacts,
                    blocks: cached.blocks,
                    actions: cached.actions,
                    root: cached.root
                )
            }
            return nil

        case .node(let node):
            let shellScreen = AGUIScreen(title: title, root: node)
            if let document {
                return document.makeScreenDocument(screen: shellScreen, screenId: "shell")
            }
            return AGUIDocument(
                id: "shell",
                title: title ?? "Loading",
                root: node
            )
        }
    }
}
