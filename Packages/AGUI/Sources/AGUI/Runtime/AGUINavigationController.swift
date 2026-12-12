import Foundation
import Observation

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

    public init(
        id: UUID = UUID(),
        destination: AGUIRouteDestination,
        title: String? = nil,
        input: [String: AGUIValue] = [:],
        sourceURL: URL? = nil
    ) {
        self.id = id
        self.destination = destination
        self.title = title
        self.input = input
        self.sourceURL = sourceURL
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
    public var activationInput: [String: AGUIValue]
    public var scope: AGUIEvaluationScope

    public init(
        document: AGUIDocument? = nil,
        sourceURL: URL? = nil,
        registry: AGUIActionRegistry? = nil,
        navigation: AGUINavigationController? = nil,
        networkController: (any AGUINetworkControlling)? = nil,
        permissionManager: AGUIPermissionManager? = nil,
        activationInput: [String: AGUIValue] = [:],
        scope: AGUIEvaluationScope = .empty
    ) {
        self.document = document
        self.sourceURL = sourceURL
        self.registry = registry
        self.navigation = navigation
        self.networkController = networkController
        self.permissionManager = permissionManager
        self.activationInput = activationInput
        self.scope = scope
    }
}

/// Observable navigation controller managing an isolated push stack and modal slot for an AGUI mini-app or modal.
@Observable
public final class AGUINavigationController {
    public var path: [AGUINavigationRoute] = []
    public var presentedModal: AGUINavigationRoute?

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
        path.append(route)
    }

    public func presentModal(_ route: AGUINavigationRoute) {
        presentedModal = route
    }

    public func pop() {
        if !path.isEmpty {
            path.removeLast()
        } else if let parent {
            parent.dismissModal()
        }
    }

    public func popToRoot() {
        path.removeAll()
    }

    public func dismissModal() {
        presentedModal = nil
    }

    public func dismiss() {
        if presentedModal != nil {
            presentedModal = nil
        } else if let parent {
            parent.dismissModal()
        } else if !path.isEmpty {
            path.removeLast()
        } else {
            onRootDismiss?()
        }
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
        scope: AGUIEvaluationScope = .empty
    ) -> AGUINavigationRoute {
        let resolvedInput = data?.resolve(from: store, scope: scope) ?? [:]
        let route = Self.makeRoute(
            destination: destination,
            input: resolvedInput,
            fromDocument: document,
            store: store,
            sourceURL: sourceURL,
            scope: scope
        )

        switch presentation {
        case .push:
            push(route)
        case .modal:
            presentModal(route)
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
        scope: AGUIEvaluationScope = .empty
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
            } else {
                return AGUINavigationRoute(
                    destination: .error("Screen '\(screenId)' was not found in this payload."),
                    title: titleOverride.map { store.interpolate($0, scope: scope) } ?? "Navigation Error",
                    input: input,
                    sourceURL: sourceURL
                )
            }

        case .remotePayload(let rawURL, let method, let headers, let encoding, let title):
            let interpolatedURL = store.interpolate(rawURL, scope: scope).trimmingCharacters(in: .whitespacesAndNewlines)
            var resolvedHeaders: [String: String] = [:]
            if let headers {
                for (key, value) in headers {
                    resolvedHeaders[key] = store.interpolate(value, scope: scope)
                }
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
            return AGUINavigationRoute(
                destination: .remotePayload(request),
                title: resolvedTitle,
                input: input,
                sourceURL: try? request.resolvedURL()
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
}
