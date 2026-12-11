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
    public var screens: [String: AGUIScreen]
    public var lifecycle: AGUILifecycle?
    public var bindings: [AGUIBinding]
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
        screens: [String: AGUIScreen] = [:],
        lifecycle: AGUILifecycle? = nil,
        bindings: [AGUIBinding] = [],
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
        self.screens = screens
        self.lifecycle = lifecycle
        self.bindings = bindings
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
        case screens
        case lifecycle
        case bindings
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
        self.screens = try container.decodeIfPresent([String: AGUIScreen].self, forKey: .screens) ?? [:]
        self.lifecycle = try container.decodeIfPresent(AGUILifecycle.self, forKey: .lifecycle)
        self.bindings = try container.decodeIfPresent([AGUIBinding].self, forKey: .bindings) ?? []
        self.root = try container.decode(AGUINode.self, forKey: .root)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(description, forKey: .description)
        try container.encodeIfPresent(icon, forKey: .icon)
        if !state.isEmpty {
            try container.encode(state, forKey: .state)
        }
        if !styles.isEmpty {
            try container.encode(styles, forKey: .styles)
        }
        if !artifacts.isEmpty {
            try container.encode(artifacts, forKey: .artifacts)
        }
        if !screens.isEmpty {
            try container.encode(screens, forKey: .screens)
        }
        try container.encodeIfPresent(lifecycle, forKey: .lifecycle)
        if !bindings.isEmpty {
            try container.encode(bindings, forKey: .bindings)
        }
        try container.encode(root, forKey: .root)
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

    /// Materializes an embedded screen from `screens[screenId]` into a standalone `AGUIDocument`
    /// with isolated state while inheriting and merging styles, artifacts, and sibling screens.
    public func makeScreenDocument(screenId: String) -> AGUIDocument? {
        guard let screen = screens[screenId] else { return nil }
        return AGUIDocument(
            schemaVersion: schemaVersion,
            id: "\(id)#\(screenId)",
            title: screen.title ?? title,
            description: nil,
            icon: icon,
            state: screen.state,
            styles: styles.merging(screen.styles) { _, screenStyle in screenStyle },
            artifacts: artifacts.merging(screen.artifacts) { _, screenArtifact in screenArtifact },
            screens: screens,
            lifecycle: screen.lifecycle,
            bindings: screen.bindings,
            root: screen.root
        )
    }
}
