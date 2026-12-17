import Foundation

/// Presentation style used when navigating to another screen, remote payload, or web page.
public enum AGUINavigationPresentation: String, Codable, Equatable, Hashable, Sendable {
    case push
    case modal
    case overlay
}

/// Structured input data passed to a navigation destination.
/// Supports both `fromState` mappings (array of keys or `{ targetKey: sourcePath }`) and static literal values.
public struct AGUINavigationData: Codable, Equatable, Hashable, Sendable {
    public var fromState: [String: String]
    public var staticValues: [String: AGUIValue]

    public init(
        fromState: [String: String] = [:],
        staticValues: [String: AGUIValue] = [:]
    ) {
        self.fromState = fromState
        self.staticValues = staticValues
    }

    public init(
        fromStateKeys keys: [String],
        staticValues: [String: AGUIValue] = [:]
    ) {
        var mapping: [String: String] = [:]
        for key in keys {
            mapping[key] = key
        }
        self.fromState = mapping
        self.staticValues = staticValues
    }

    private enum CodingKeys: String, CodingKey {
        case fromState
        case staticValues = "static"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        if container.contains(.fromState) {
            if let keys = try? container.decode([String].self, forKey: .fromState) {
                var mapping: [String: String] = [:]
                for key in keys {
                    mapping[key] = key
                }
                self.fromState = mapping
            } else {
                self.fromState = try container.decode([String: String].self, forKey: .fromState)
            }
        } else {
            self.fromState = [:]
        }

        self.staticValues = try container.decodeIfPresent([String: AGUIValue].self, forKey: .staticValues) ?? [:]
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if !fromState.isEmpty {
            try container.encode(fromState, forKey: .fromState)
        }
        if !staticValues.isEmpty {
            try container.encode(staticValues, forKey: .staticValues)
        }
    }

    /// Resolves static values (with string interpolation) and state paths against `store` and optional `scope`.
    public func resolve(from store: AGUIStateStore, scope: AGUIEvaluationScope = .empty) -> [String: AGUIValue] {
        var resolved: [String: AGUIValue] = [:]
        for (key, value) in staticValues {
            if case .string(let template) = value, template.contains("{{") {
                resolved[key] = .string(store.interpolate(template, scope: scope))
            } else {
                resolved[key] = value
            }
        }
        for (targetKey, sourcePath) in fromState {
            if let value = store.value(forPath: sourcePath, scope: scope) {
                resolved[targetKey] = value
            }
        }
        return resolved
    }
}

/// Target destination for a `navigate` action.
public enum AGUINavigationDestination: Codable, Equatable, Sendable {
    case screen(screenId: String, title: String? = nil)
    case inlineScreen(screen: AGUIScreen, screenId: String? = nil, title: String? = nil)
    case remotePayload(
        url: String,
        method: AGUIHTTPMethod? = nil,
        headers: [String: String]? = nil,
        encoding: AGUIParameterEncoding? = nil,
        title: String? = nil,
        shell: AGUIShellSpecification? = nil,
        cacheBlockId: String? = nil
    )
    case webView(url: String, title: String? = nil)
    case unknown(type: String)

    private enum CodingKeys: String, CodingKey {
        case type
        case screenId
        case screen
        case url
        case method
        case headers
        case encoding
        case title
        case shell
        case cacheBlockId
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)

        switch type {
        case "screen":
            let screenId = try container.decode(String.self, forKey: .screenId)
            let title = try container.decodeIfPresent(String.self, forKey: .title)
            self = .screen(screenId: screenId, title: title)

        case "inlineScreen":
            let screen = try container.decode(AGUIScreen.self, forKey: .screen)
            let screenId = try container.decodeIfPresent(String.self, forKey: .screenId)
            let title = try container.decodeIfPresent(String.self, forKey: .title)
            self = .inlineScreen(screen: screen, screenId: screenId, title: title)

        case "remotePayload":
            let url = try container.decode(String.self, forKey: .url)
            let method = try container.decodeIfPresent(AGUIHTTPMethod.self, forKey: .method)
            let headers = try container.decodeIfPresent([String: String].self, forKey: .headers)
            let encoding = try container.decodeIfPresent(AGUIParameterEncoding.self, forKey: .encoding)
            let title = try container.decodeIfPresent(String.self, forKey: .title)
            let shell = try container.decodeIfPresent(AGUIShellSpecification.self, forKey: .shell)
            let cacheBlockId = try container.decodeIfPresent(String.self, forKey: .cacheBlockId)
            self = .remotePayload(
                url: url,
                method: method,
                headers: headers,
                encoding: encoding,
                title: title,
                shell: shell,
                cacheBlockId: cacheBlockId
            )

        case "webView":
            let url = try container.decode(String.self, forKey: .url)
            let title = try container.decodeIfPresent(String.self, forKey: .title)
            self = .webView(url: url, title: title)

        default:
            self = .unknown(type: type)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .screen(let screenId, let title):
            try container.encode("screen", forKey: .type)
            try container.encode(screenId, forKey: .screenId)
            try container.encodeIfPresent(title, forKey: .title)

        case .inlineScreen(let screen, let screenId, let title):
            try container.encode("inlineScreen", forKey: .type)
            try container.encode(screen, forKey: .screen)
            try container.encodeIfPresent(screenId, forKey: .screenId)
            try container.encodeIfPresent(title, forKey: .title)

        case .remotePayload(let url, let method, let headers, let encoding, let title, let shell, let cacheBlockId):
            try container.encode("remotePayload", forKey: .type)
            try container.encode(url, forKey: .url)
            try container.encodeIfPresent(method, forKey: .method)
            try container.encodeIfPresent(headers, forKey: .headers)
            try container.encodeIfPresent(encoding, forKey: .encoding)
            try container.encodeIfPresent(title, forKey: .title)
            try container.encodeIfPresent(shell, forKey: .shell)
            try container.encodeIfPresent(cacheBlockId, forKey: .cacheBlockId)

        case .webView(let url, let title):
            try container.encode("webView", forKey: .type)
            try container.encode(url, forKey: .url)
            try container.encodeIfPresent(title, forKey: .title)

        case .unknown(let type):
            try container.encode(type, forKey: .type)
        }
    }
}
