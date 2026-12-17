import Foundation

// MARK: - Payload-Driven Refresh Policy

/// Declarative polling policy attached to an `AGUIDocument`, `AGUIScreen`, or `AGUIServerResponse`.
/// Automatically runs on a lifecycle-scoped timer (pausing on `willDeactivate`, resuming on `willActivate`)
/// and stops cleanly when `stopWhen` evaluates true or the server returns `"refresh": null`.
public struct AGUIRefreshPolicy: Codable, Equatable, Hashable, Sendable {
    public var interval: Double
    public var endpoint: String?
    public var method: AGUIHTTPMethod?
    public var headers: [String: String]?
    public var data: AGUINavigationData?
    public var includeAppState: [String]?
    public var event: String?
    public var stopWhen: String?
    public var onlyWhileActive: Bool?

    public init(
        interval: Double,
        endpoint: String? = nil,
        method: AGUIHTTPMethod? = nil,
        headers: [String: String]? = nil,
        data: AGUINavigationData? = nil,
        includeAppState: [String]? = nil,
        event: String? = nil,
        stopWhen: String? = nil,
        onlyWhileActive: Bool? = nil
    ) {
        self.interval = interval
        self.endpoint = endpoint
        self.method = method
        self.headers = headers
        self.data = data
        self.includeAppState = includeAppState
        self.event = event
        self.stopWhen = stopWhen
        self.onlyWhileActive = onlyWhileActive
    }

    private enum CodingKeys: String, CodingKey {
        case interval
        case intervalSeconds
        case endpoint
        case url
        case method
        case headers
        case data
        case includeAppState
        case event
        case stopWhen
        case onlyWhileActive
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let seconds = try container.decodeIfPresent(Double.self, forKey: .interval)
            ?? container.decodeIfPresent(Double.self, forKey: .intervalSeconds) {
            self.interval = seconds
        } else {
            throw DecodingError.keyNotFound(
                CodingKeys.interval,
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "AGUIRefreshPolicy requires 'interval' (or 'intervalSeconds')."
                )
            )
        }
        self.endpoint = try container.decodeIfPresent(String.self, forKey: .endpoint)
            ?? container.decodeIfPresent(String.self, forKey: .url)
        self.method = try container.decodeIfPresent(AGUIHTTPMethod.self, forKey: .method)
        self.headers = try container.decodeIfPresent([String: String].self, forKey: .headers)
        self.data = try container.decodeIfPresent(AGUINavigationData.self, forKey: .data)
        self.includeAppState = try container.decodeIfPresent([String].self, forKey: .includeAppState)
        self.event = try container.decodeIfPresent(String.self, forKey: .event)
        self.stopWhen = try container.decodeIfPresent(String.self, forKey: .stopWhen)
        self.onlyWhileActive = try container.decodeIfPresent(Bool.self, forKey: .onlyWhileActive)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(interval, forKey: .interval)
        try container.encodeIfPresent(endpoint, forKey: .endpoint)
        try container.encodeIfPresent(method, forKey: .method)
        try container.encodeIfPresent(headers, forKey: .headers)
        try container.encodeIfPresent(data, forKey: .data)
        try container.encodeIfPresent(includeAppState, forKey: .includeAppState)
        try container.encodeIfPresent(event, forKey: .event)
        try container.encodeIfPresent(stopWhen, forKey: .stopWhen)
        try container.encodeIfPresent(onlyWhileActive, forKey: .onlyWhileActive)
    }
}

/// Tri-state refresh instruction inside `AGUIServerResponse`:
/// - `.unchanged`: key omitted; keep existing refresh policy running.
/// - `.set(policy)`: start or update the active refresh cadence.
/// - `.stop`: explicit `"refresh": null`; stop refreshing immediately.
public enum AGUIRefreshUpdate: Equatable, Sendable {
    case unchanged
    case set(AGUIRefreshPolicy)
    case stop
}

// MARK: - Client → Server Callback Envelope

/// Client device/runtime metadata sent alongside every `callback` request.
public struct AGUICallbackContext: Codable, Equatable, Sendable {
    public var platform: String
    public var locale: String
    public var timezone: String

    public init(
        platform: String = AGUICallbackContext.currentPlatform,
        locale: String = Locale.current.identifier,
        timezone: String = TimeZone.current.identifier
    ) {
        self.platform = platform
        self.locale = locale
        self.timezone = timezone
    }

    public static var currentPlatform: String {
        #if os(iOS)
        return "ios"
        #elseif os(macOS)
        return "macos"
        #else
        return "unknown"
        #endif
    }
}

/// Standardized Client → Server JSON request body sent by `AGUIAction.callback`.
public struct AGUICallbackEnvelope: Codable, Equatable, Sendable {
    public var event: String
    public var appId: String?
    public var screenId: String?
    public var schemaVersion: String
    public var payload: [String: AGUIValue]
    public var appState: [String: AGUIValue]?
    public var context: AGUICallbackContext

    public init(
        event: String,
        appId: String? = nil,
        screenId: String? = nil,
        schemaVersion: String = AGUIDocument.currentSchemaVersion,
        payload: [String: AGUIValue] = [:],
        appState: [String: AGUIValue]? = nil,
        context: AGUICallbackContext = AGUICallbackContext()
    ) {
        self.event = event
        self.appId = appId
        self.screenId = screenId
        self.schemaVersion = schemaVersion
        self.payload = payload
        self.appState = appState
        self.context = context
    }
}

// MARK: - Server → Client Hydration & Directive Envelope

/// Targeted update for a named `screenSlot` delivered inside `AGUIServerResponse.slots`.
public struct AGUISlotUpdate: Codable, Equatable, Sendable {
    public var screen: AGUIScreen?
    public var templateRef: String?
    public var screenId: String?
    public var state: [String: AGUIValue]?
    public var node: AGUINode?

    public init(
        screen: AGUIScreen? = nil,
        templateRef: String? = nil,
        screenId: String? = nil,
        state: [String: AGUIValue]? = nil,
        node: AGUINode? = nil
    ) {
        self.screen = screen
        self.templateRef = templateRef
        self.screenId = screenId
        self.state = state
        self.node = node
    }

    private enum CodingKeys: String, CodingKey {
        case screen
        case templateRef
        case screenId
        case state
        case node
        case root
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if container.contains(.root) && !container.contains(.screen) {
            self.screen = try AGUIScreen(from: decoder)
            self.templateRef = nil
            self.screenId = nil
            self.state = nil
            self.node = nil
            return
        }
        self.screen = try container.decodeIfPresent(AGUIScreen.self, forKey: .screen)
        self.templateRef = try container.decodeIfPresent(String.self, forKey: .templateRef)
        self.screenId = try container.decodeIfPresent(String.self, forKey: .screenId)
        self.state = try container.decodeIfPresent([String: AGUIValue].self, forKey: .state)
        self.node = try container.decodeIfPresent(AGUINode.self, forKey: .node)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(screen, forKey: .screen)
        try container.encodeIfPresent(templateRef, forKey: .templateRef)
        try container.encodeIfPresent(screenId, forKey: .screenId)
        try container.encodeIfPresent(state, forKey: .state)
        try container.encodeIfPresent(node, forKey: .node)
    }
}

/// Unified, runtime-agnostic Server → Client JSON directive returned by callback and hydration endpoints
/// (Cloud Run, n8n Webhooks, or in-process `mockServices`).
public struct AGUIServerResponse: Codable, Equatable, Sendable {
    public var aguiResponse: String?
    public var state: [String: AGUIValue]?
    public var appState: [String: AGUIValue]?
    public var actions: [AGUIAction]?
    public var screen: AGUIScreen?
    public var screens: [String: AGUIScreen]?
    public var templateRef: String?
    public var screenId: String?
    public var presentation: AGUINavigationPresentation?
    public var slots: [String: AGUISlotUpdate]?
    public var refresh: AGUIRefreshUpdate
    public var prefetch: [AGUIBlockReference]?
    public var imports: [AGUIBlockReference]?

    public init(
        aguiResponse: String? = AGUIDocument.currentSchemaVersion,
        state: [String: AGUIValue]? = nil,
        appState: [String: AGUIValue]? = nil,
        actions: [AGUIAction]? = nil,
        screen: AGUIScreen? = nil,
        screens: [String: AGUIScreen]? = nil,
        templateRef: String? = nil,
        screenId: String? = nil,
        presentation: AGUINavigationPresentation? = nil,
        slots: [String: AGUISlotUpdate]? = nil,
        refresh: AGUIRefreshUpdate = .unchanged,
        prefetch: [AGUIBlockReference]? = nil,
        imports: [AGUIBlockReference]? = nil
    ) {
        self.aguiResponse = aguiResponse
        self.state = state
        self.appState = appState
        self.actions = actions
        self.screen = screen
        self.screens = screens
        self.templateRef = templateRef
        self.screenId = screenId
        self.presentation = presentation
        self.slots = slots
        self.refresh = refresh
        self.prefetch = prefetch
        self.imports = imports
    }

    private enum CodingKeys: String, CodingKey {
        case aguiResponse
        case state
        case appState
        case action
        case actions
        case screen
        case screens
        case templateRef
        case screenId
        case presentation
        case slots
        case refresh
        case prefetch
        case imports
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.aguiResponse = try container.decodeIfPresent(String.self, forKey: .aguiResponse)
        self.state = try container.decodeIfPresent([String: AGUIValue].self, forKey: .state)
        self.appState = try container.decodeIfPresent([String: AGUIValue].self, forKey: .appState)

        var resolvedActions: [AGUIAction] = []
        if let single = try container.decodeIfPresent(AGUIAction.self, forKey: .action) {
            resolvedActions.append(single)
        }
        if let list = try container.decodeIfPresent([AGUIAction].self, forKey: .actions) {
            resolvedActions.append(contentsOf: list)
        }
        self.actions = resolvedActions.isEmpty ? nil : resolvedActions

        self.screen = try container.decodeIfPresent(AGUIScreen.self, forKey: .screen)
        self.screens = try container.decodeIfPresent([String: AGUIScreen].self, forKey: .screens)
        self.templateRef = try container.decodeIfPresent(String.self, forKey: .templateRef)
        self.screenId = try container.decodeIfPresent(String.self, forKey: .screenId)
        self.presentation = try container.decodeIfPresent(AGUINavigationPresentation.self, forKey: .presentation)
        self.slots = try container.decodeIfPresent([String: AGUISlotUpdate].self, forKey: .slots)

        if container.contains(.refresh) {
            if (try? container.decodeNil(forKey: .refresh)) == true {
                self.refresh = .stop
            } else {
                self.refresh = .set(try container.decode(AGUIRefreshPolicy.self, forKey: .refresh))
            }
        } else {
            self.refresh = .unchanged
        }

        self.prefetch = try container.decodeIfPresent([AGUIBlockReference].self, forKey: .prefetch)
        self.imports = try container.decodeIfPresent([AGUIBlockReference].self, forKey: .imports)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(aguiResponse, forKey: .aguiResponse)
        try container.encodeIfPresent(state, forKey: .state)
        try container.encodeIfPresent(appState, forKey: .appState)
        if let actions, !actions.isEmpty {
            try container.encode(actions, forKey: .actions)
        }
        try container.encodeIfPresent(screen, forKey: .screen)
        try container.encodeIfPresent(screens, forKey: .screens)
        try container.encodeIfPresent(templateRef, forKey: .templateRef)
        try container.encodeIfPresent(screenId, forKey: .screenId)
        try container.encodeIfPresent(presentation, forKey: .presentation)
        try container.encodeIfPresent(slots, forKey: .slots)
        switch refresh {
        case .unchanged:
            break
        case .stop:
            try container.encodeNil(forKey: .refresh)
        case .set(let policy):
            try container.encode(policy, forKey: .refresh)
        }
        try container.encodeIfPresent(prefetch, forKey: .prefetch)
        try container.encodeIfPresent(imports, forKey: .imports)
    }
}

// MARK: - Native Feedback Models (Toast / Alert / Confirm)

public enum AGUIToastStyle: String, Codable, Equatable, Hashable, Sendable {
    case info
    case success
    case warning
    case error
}

public struct AGUIToastMessage: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let message: String
    public let style: AGUIToastStyle
    public let duration: Double

    public init(
        id: UUID = UUID(),
        message: String,
        style: AGUIToastStyle = .info,
        duration: Double = 3.0
    ) {
        self.id = id
        self.message = message
        self.style = style
        self.duration = duration
    }
}

public struct AGUIAlertButton: Codable, Equatable, Sendable {
    public var label: String
    public var role: AGUIButtonRole?
    public var actions: [AGUIAction]

    public init(
        label: String,
        role: AGUIButtonRole? = nil,
        actions: [AGUIAction] = []
    ) {
        self.label = label
        self.role = role
        self.actions = actions
    }

    private enum CodingKeys: String, CodingKey {
        case label
        case role
        case action
        case actions
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.label = try container.decode(String.self, forKey: .label)
        self.role = try container.decodeIfPresent(AGUIButtonRole.self, forKey: .role)
        var resolved: [AGUIAction] = []
        if let single = try container.decodeIfPresent(AGUIAction.self, forKey: .action) {
            resolved.append(single)
        }
        if let list = try container.decodeIfPresent([AGUIAction].self, forKey: .actions) {
            resolved.append(contentsOf: list)
        }
        self.actions = resolved
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(label, forKey: .label)
        try container.encodeIfPresent(role, forKey: .role)
        if actions.count == 1, let first = actions.first {
            try container.encode(first, forKey: .action)
        } else if !actions.isEmpty {
            try container.encode(actions, forKey: .actions)
        }
    }
}

public struct AGUIAlertPresentation: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let title: String
    public let message: String?
    public let isConfirmationDialog: Bool
    public let buttons: [AGUIAlertButton]

    public init(
        id: UUID = UUID(),
        title: String,
        message: String? = nil,
        isConfirmationDialog: Bool = false,
        buttons: [AGUIAlertButton]
    ) {
        self.id = id
        self.title = title
        self.message = message
        self.isConfirmationDialog = isConfirmationDialog
        self.buttons = buttons
    }
}
