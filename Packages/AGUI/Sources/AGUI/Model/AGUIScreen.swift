import Foundation

/// Lifecycle hooks executed when an AGUI document or embedded screen mounts, activates, or deactivates.
public struct AGUILifecycle: Codable, Equatable, Sendable {
    /// Executed strictly once per screen instance on its first activation (before `willActivate`).
    public var onMount: [AGUIAction]
    public var willActivate: [AGUIAction]
    public var willDeactivate: [AGUIAction]

    public init(
        onMount: [AGUIAction] = [],
        willActivate: [AGUIAction] = [],
        willDeactivate: [AGUIAction] = []
    ) {
        self.onMount = onMount
        self.willActivate = willActivate
        self.willDeactivate = willDeactivate
    }

    private enum CodingKeys: String, CodingKey {
        case onMount
        case willActivate
        case willDeactivate
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.onMount = try Self.decodeActions(from: container, forKey: .onMount)
        self.willActivate = try Self.decodeActions(from: container, forKey: .willActivate)
        self.willDeactivate = try Self.decodeActions(from: container, forKey: .willDeactivate)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if !onMount.isEmpty {
            try container.encode(onMount, forKey: .onMount)
        }
        if !willActivate.isEmpty {
            try container.encode(willActivate, forKey: .willActivate)
        }
        if !willDeactivate.isEmpty {
            try container.encode(willDeactivate, forKey: .willDeactivate)
        }
    }

    private static func decodeActions(
        from container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) throws -> [AGUIAction] {
        guard container.contains(key) else { return [] }
        if let list = try? container.decode([AGUIAction].self, forKey: key) {
            return list
        }
        if let single = try? container.decode(AGUIAction.self, forKey: key) {
            return [single]
        }
        return try container.decode([AGUIAction].self, forKey: key)
    }
}

/// Navigation bar presentation preference for a document or embedded screen.
public enum AGUINavigationBarDisplayMode: String, Codable, Equatable, Sendable {
    case automatic
    case inline
    case large
    case hidden
}

/// An embedded secondary screen defined inside `AGUIDocument.screens`.
/// Each screen owns isolated runtime state while inheriting parent document styles and artifacts.
public struct AGUIScreen: Codable, Equatable, Sendable {
    public var title: String?
    public var navigationBarDisplayMode: AGUINavigationBarDisplayMode?
    public var overlayOptions: AGUIOverlayOptions?
    public var state: [String: AGUIValue]
    public var styles: [String: AGUIStyle]
    public var artifacts: [String: AGUIArtifact]
    public var blocks: [String: AGUINode]
    public var actions: [String: [AGUIAction]]
    public var imports: [AGUIBlockReference]
    public var prefetch: [AGUIBlockReference]
    public var refresh: AGUIRefreshPolicy?
    public var lifecycle: AGUILifecycle?
    public var bindings: [AGUIBinding]
    public var root: AGUINode

    public init(
        title: String? = nil,
        navigationBarDisplayMode: AGUINavigationBarDisplayMode? = nil,
        overlayOptions: AGUIOverlayOptions? = nil,
        state: [String: AGUIValue] = [:],
        styles: [String: AGUIStyle] = [:],
        artifacts: [String: AGUIArtifact] = [:],
        blocks: [String: AGUINode] = [:],
        actions: [String: [AGUIAction]] = [:],
        imports: [AGUIBlockReference] = [],
        prefetch: [AGUIBlockReference] = [],
        refresh: AGUIRefreshPolicy? = nil,
        lifecycle: AGUILifecycle? = nil,
        bindings: [AGUIBinding] = [],
        root: AGUINode
    ) {
        self.title = title
        self.navigationBarDisplayMode = navigationBarDisplayMode
        self.overlayOptions = overlayOptions
        self.state = state
        self.styles = styles
        self.artifacts = artifacts
        self.blocks = blocks
        self.actions = actions
        self.imports = imports
        self.prefetch = prefetch
        self.refresh = refresh
        self.lifecycle = lifecycle
        self.bindings = bindings
        self.root = root
    }

    private enum CodingKeys: String, CodingKey {
        case title
        case navigationBarDisplayMode
        case overlayOptions
        case state
        case styles
        case artifacts
        case blocks
        case actions
        case imports
        case prefetch
        case refresh
        case lifecycle
        case bindings
        case root
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.title = try container.decodeIfPresent(String.self, forKey: .title)
        self.navigationBarDisplayMode = try container.decodeIfPresent(
            AGUINavigationBarDisplayMode.self,
            forKey: .navigationBarDisplayMode
        )
        self.overlayOptions = try container.decodeIfPresent(AGUIOverlayOptions.self, forKey: .overlayOptions)
        self.state = try container.decodeIfPresent([String: AGUIValue].self, forKey: .state) ?? [:]
        self.styles = try container.decodeIfPresent([String: AGUIStyle].self, forKey: .styles) ?? [:]
        self.artifacts = try container.decodeIfPresent([String: AGUIArtifact].self, forKey: .artifacts) ?? [:]
        self.blocks = try container.decodeIfPresent([String: AGUINode].self, forKey: .blocks) ?? [:]
        self.actions = try container.decodeIfPresent(AGUINamedActionMap.self, forKey: .actions)?.map ?? [:]
        self.imports = try container.decodeIfPresent([AGUIBlockReference].self, forKey: .imports) ?? []
        self.prefetch = try container.decodeIfPresent([AGUIBlockReference].self, forKey: .prefetch) ?? []
        self.refresh = try container.decodeIfPresent(AGUIRefreshPolicy.self, forKey: .refresh)
        self.lifecycle = try container.decodeIfPresent(AGUILifecycle.self, forKey: .lifecycle)
        self.bindings = try container.decodeIfPresent([AGUIBinding].self, forKey: .bindings) ?? []
        self.root = try container.decode(AGUINode.self, forKey: .root)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(title, forKey: .title)
        try container.encodeIfPresent(navigationBarDisplayMode, forKey: .navigationBarDisplayMode)
        try container.encodeIfPresent(overlayOptions, forKey: .overlayOptions)
        if !state.isEmpty {
            try container.encode(state, forKey: .state)
        }
        if !styles.isEmpty {
            try container.encode(styles, forKey: .styles)
        }
        if !artifacts.isEmpty {
            try container.encode(artifacts, forKey: .artifacts)
        }
        if !blocks.isEmpty {
            try container.encode(blocks, forKey: .blocks)
        }
        if !actions.isEmpty {
            try container.encode(AGUINamedActionMap(actions), forKey: .actions)
        }
        if !imports.isEmpty {
            try container.encode(imports, forKey: .imports)
        }
        if !prefetch.isEmpty {
            try container.encode(prefetch, forKey: .prefetch)
        }
        try container.encodeIfPresent(refresh, forKey: .refresh)
        try container.encodeIfPresent(lifecycle, forKey: .lifecycle)
        if !bindings.isEmpty {
            try container.encode(bindings, forKey: .bindings)
        }
        try container.encode(root, forKey: .root)
    }
}
