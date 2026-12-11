import Foundation

/// Context passed to a host-registered custom action handler.
public struct AGUIActionContext {
    public let actionName: String
    public let payload: [String: AGUIValue]
    public let state: AGUIStateStore
    public let navigation: AGUINavigationController?
    public let sourceURL: URL?
    public let activationInput: [String: AGUIValue]

    public init(
        actionName: String,
        payload: [String: AGUIValue],
        state: AGUIStateStore,
        navigation: AGUINavigationController? = nil,
        sourceURL: URL? = nil,
        activationInput: [String: AGUIValue] = [:]
    ) {
        self.actionName = actionName
        self.payload = payload
        self.state = state
        self.navigation = navigation
        self.sourceURL = sourceURL
        self.activationInput = activationInput
    }
}

/// Extensible registry allowing host apps or library extensions to handle `"custom"` actions.
public final class AGUIActionRegistry {
    public typealias Handler = (AGUIActionContext) -> Void

    private var handlers: [String: Handler] = [:]
    private var fallbackHandler: Handler?

    public init(handlers: [String: Handler] = [:], fallbackHandler: Handler? = nil) {
        self.handlers = handlers
        self.fallbackHandler = fallbackHandler
    }

    public func register(_ name: String, handler: @escaping Handler) {
        handlers[name] = handler
    }

    public func onUnhandled(_ handler: @escaping Handler) {
        fallbackHandler = handler
    }

    @discardableResult
    public func dispatch(_ context: AGUIActionContext) -> Bool {
        if let handler = handlers[context.actionName] {
            handler(context)
            return true
        }
        fallbackHandler?(context)
        return false
    }
}
