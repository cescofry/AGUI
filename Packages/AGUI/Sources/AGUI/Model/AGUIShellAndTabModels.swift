import Foundation

// MARK: - Skeleton Shimmer View Model

/// Shape style rendered by a native `skeleton` placeholder node.
public enum AGUISkeletonShape: String, Codable, Equatable, Hashable, Sendable {
    case rect
    case capsule
    case circle
    case text

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        switch raw {
        case "rect", "rectangle", "roundedRectangle":
            self = .rect
        case "capsule":
            self = .capsule
        case "circle":
            self = .circle
        case "text", "lines":
            self = .text
        default:
            self = .rect
        }
    }
}

// MARK: - Instant Minimal Shell Specification

/// Declares an instant 0ms minimal shell rendered while a remote destination or remote slot hydrates.
/// Accepts either a screen/block ID string (`"orderDetailShell"`), `{ "screenId": "..." }`, or an inline `AGUINode` tree.
public enum AGUIShellSpecification: Codable, Equatable, Sendable {
    case screenId(String)
    case node(AGUINode)

    private enum CodingKeys: String, CodingKey {
        case screenId
        case type
    }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let id = try? single.decode(String.self) {
            self = .screenId(id)
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let id = try container.decodeIfPresent(String.self, forKey: .screenId),
           !container.contains(.type) {
            self = .screenId(id)
            return
        }
        self = .node(try AGUINode(from: decoder))
    }

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .screenId(let id):
            var container = encoder.singleValueContainer()
            try container.encode(id)
        case .node(let node):
            try node.encode(to: encoder)
        }
    }
}

// MARK: - Native Tabs Container Model

/// Tab definition rendered inside a `tabs` (`SwiftUI.TabView`) container.
public struct AGUITabItem: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var title: String
    public var systemImage: String?
    public var badge: String?
    public var badgeBind: String?
    public var screenId: String?
    public var url: String?
    public var method: AGUIHTTPMethod?
    public var headers: [String: String]?
    public var shell: AGUIShellSpecification?
    public var cacheBlockId: String?
    public var node: AGUINode?
    public var data: AGUINavigationData?

    public init(
        id: String,
        title: String,
        systemImage: String? = nil,
        badge: String? = nil,
        badgeBind: String? = nil,
        screenId: String? = nil,
        url: String? = nil,
        method: AGUIHTTPMethod? = nil,
        headers: [String: String]? = nil,
        shell: AGUIShellSpecification? = nil,
        cacheBlockId: String? = nil,
        node: AGUINode? = nil,
        data: AGUINavigationData? = nil
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.badge = badge
        self.badgeBind = badgeBind
        self.screenId = screenId
        self.url = url
        self.method = method
        self.headers = headers
        self.shell = shell
        self.cacheBlockId = cacheBlockId
        self.node = node
        self.data = data
    }
}
