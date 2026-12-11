import Foundation

/// Top-level JSON payload defining an AGUI application or screen.
public struct AGUIDocument: Codable, Equatable, Identifiable, Sendable {
    public static let currentSchemaVersion = "0.2"

    public var schemaVersion: String
    public var id: String
    public var title: String
    public var description: String?
    public var icon: String?
    public var state: [String: AGUIValue]
    public var styles: [String: AGUIStyle]
    public var artifacts: [String: AGUIArtifact]
    public var root: AGUINode

    public init(
        schemaVersion: String = AGUIDocument.currentSchemaVersion,
        id: String,
        title: String,
        description: String? = nil,
        icon: String? = nil,
        state: [String: AGUIValue] = [:],
        styles: [String: AGUIStyle] = [:],
        artifacts: [String: AGUIArtifact] = [:],
        root: AGUINode
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.title = title
        self.description = description
        self.icon = icon
        self.state = state
        self.styles = styles
        self.artifacts = artifacts
        self.root = root
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case id
        case title
        case description
        case icon
        case state
        case styles
        case artifacts
        case root
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decodeIfPresent(String.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.title = try container.decode(String.self, forKey: .title)
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.icon = try container.decodeIfPresent(String.self, forKey: .icon)
        self.state = try container.decodeIfPresent([String: AGUIValue].self, forKey: .state) ?? [:]
        self.styles = try container.decodeIfPresent([String: AGUIStyle].self, forKey: .styles) ?? [:]
        self.artifacts = try container.decodeIfPresent([String: AGUIArtifact].self, forKey: .artifacts) ?? [:]
        self.root = try container.decode(AGUINode.self, forKey: .root)
    }

    /// Resolves named styles (`node.style`, `node.styles`) and `node.inlineStyle` in left-to-right precedence order.
    public func resolvedStyle(for node: AGUINode) -> AGUIStyle {
        var resolved = AGUIStyle()
        if let styleName = node.style, let named = styles[styleName] {
            resolved = resolved.merged(with: named)
        }
        if let styleNames = node.styles {
            for name in styleNames {
                if let named = styles[name] {
                    resolved = resolved.merged(with: named)
                }
            }
        }
        if let inline = node.inlineStyle {
            resolved = resolved.merged(with: inline)
        }
        return resolved
    }
}
