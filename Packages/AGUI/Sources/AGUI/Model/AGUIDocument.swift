import Foundation

/// Top-level JSON payload defining an AGUI application or screen.
public struct AGUIDocument: Codable, Equatable, Identifiable, Sendable {
    public static let currentSchemaVersion = "0.4"

    public var schemaVersion: String
    public var id: String
    public var title: String
    public var description: String?
    public var icon: String?
    public var navigationBarDisplayMode: AGUINavigationBarDisplayMode?
    public var overlayOptions: AGUIOverlayOptions?
    public var state: [String: AGUIValue]
    public var appState: [String: AGUIValue]
    public var persistedAppStateKeys: [String]
    public var styles: [String: AGUIStyle]
    public var artifacts: [String: AGUIArtifact]
    public var blocks: [String: AGUINode]
    public var actions: [String: [AGUIAction]]
    public var imports: [AGUIBlockReference]
    public var prefetch: [AGUIBlockReference]
    public var refresh: AGUIRefreshPolicy?
    public var screens: [String: AGUIScreen]
    public var lifecycle: AGUILifecycle?
    public var bindings: [AGUIBinding]
    public var mockServices: [AGUIMockServiceEndpoint]
    public var mockServerState: [String: AGUIValue]
    public var permissions: [AGUIPermissionDeclaration]
    public var networkDomains: [String]
    public var root: AGUINode

    public init(
        schemaVersion: String = AGUIDocument.currentSchemaVersion,
        id: String,
        title: String,
        description: String? = nil,
        icon: String? = nil,
        navigationBarDisplayMode: AGUINavigationBarDisplayMode? = nil,
        overlayOptions: AGUIOverlayOptions? = nil,
        state: [String: AGUIValue] = [:],
        appState: [String: AGUIValue] = [:],
        persistedAppStateKeys: [String] = [],
        styles: [String: AGUIStyle] = [:],
        artifacts: [String: AGUIArtifact] = [:],
        blocks: [String: AGUINode] = [:],
        actions: [String: [AGUIAction]] = [:],
        imports: [AGUIBlockReference] = [],
        prefetch: [AGUIBlockReference] = [],
        refresh: AGUIRefreshPolicy? = nil,
        screens: [String: AGUIScreen] = [:],
        lifecycle: AGUILifecycle? = nil,
        bindings: [AGUIBinding] = [],
        mockServices: [AGUIMockServiceEndpoint] = [],
        mockServerState: [String: AGUIValue] = [:],
        permissions: [AGUIPermissionDeclaration] = [],
        networkDomains: [String] = [],
        root: AGUINode
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.title = title
        self.description = description
        self.icon = icon
        self.navigationBarDisplayMode = navigationBarDisplayMode
        self.overlayOptions = overlayOptions
        self.state = state
        self.appState = appState
        self.persistedAppStateKeys = persistedAppStateKeys
        self.styles = styles
        self.artifacts = artifacts
        self.blocks = blocks
        self.actions = actions
        self.imports = imports
        self.prefetch = prefetch
        self.refresh = refresh
        self.screens = screens
        self.lifecycle = lifecycle
        self.bindings = bindings
        self.mockServices = mockServices
        self.mockServerState = mockServerState
        self.permissions = permissions
        self.networkDomains = networkDomains
        self.root = root
    }

    private enum CodingKeys: String, CodingKey {
        case schemaVersion
        case id
        case title
        case description
        case icon
        case navigationBarDisplayMode
        case overlayOptions
        case state
        case appState
        case persistedAppStateKeys
        case styles
        case artifacts
        case blocks
        case actions
        case imports
        case prefetch
        case refresh
        case screens
        case lifecycle
        case bindings
        case mockServices
        case mockServerState
        case permissions
        case networkDomains
        case root
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decodeIfPresent(String.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.title = try container.decode(String.self, forKey: .title)
        self.description = try container.decodeIfPresent(String.self, forKey: .description)
        self.icon = try container.decodeIfPresent(String.self, forKey: .icon)
        self.navigationBarDisplayMode = try container.decodeIfPresent(
            AGUINavigationBarDisplayMode.self,
            forKey: .navigationBarDisplayMode
        )
        self.overlayOptions = try container.decodeIfPresent(AGUIOverlayOptions.self, forKey: .overlayOptions)
        self.state = try container.decodeIfPresent([String: AGUIValue].self, forKey: .state) ?? [:]
        self.appState = try container.decodeIfPresent([String: AGUIValue].self, forKey: .appState) ?? [:]
        self.persistedAppStateKeys = try container.decodeIfPresent([String].self, forKey: .persistedAppStateKeys) ?? []
        self.styles = try container.decodeIfPresent([String: AGUIStyle].self, forKey: .styles) ?? [:]
        self.artifacts = try container.decodeIfPresent([String: AGUIArtifact].self, forKey: .artifacts) ?? [:]
        self.blocks = try container.decodeIfPresent([String: AGUINode].self, forKey: .blocks) ?? [:]
        self.actions = try container.decodeIfPresent(AGUINamedActionMap.self, forKey: .actions)?.map ?? [:]
        self.imports = try container.decodeIfPresent([AGUIBlockReference].self, forKey: .imports) ?? []
        self.prefetch = try container.decodeIfPresent([AGUIBlockReference].self, forKey: .prefetch) ?? []
        self.refresh = try container.decodeIfPresent(AGUIRefreshPolicy.self, forKey: .refresh)
        self.screens = try container.decodeIfPresent([String: AGUIScreen].self, forKey: .screens) ?? [:]
        self.lifecycle = try container.decodeIfPresent(AGUILifecycle.self, forKey: .lifecycle)
        self.bindings = try container.decodeIfPresent([AGUIBinding].self, forKey: .bindings) ?? []
        self.mockServices = try container.decodeIfPresent([AGUIMockServiceEndpoint].self, forKey: .mockServices) ?? []
        self.mockServerState = try container.decodeIfPresent([String: AGUIValue].self, forKey: .mockServerState) ?? [:]
        self.permissions = try container.decodeIfPresent([AGUIPermissionDeclaration].self, forKey: .permissions) ?? []
        self.networkDomains = try container.decodeIfPresent([String].self, forKey: .networkDomains) ?? []
        self.root = try container.decode(AGUINode.self, forKey: .root)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(schemaVersion, forKey: .schemaVersion)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encodeIfPresent(description, forKey: .description)
        try container.encodeIfPresent(icon, forKey: .icon)
        try container.encodeIfPresent(navigationBarDisplayMode, forKey: .navigationBarDisplayMode)
        try container.encodeIfPresent(overlayOptions, forKey: .overlayOptions)
        if !state.isEmpty {
            try container.encode(state, forKey: .state)
        }
        if !appState.isEmpty {
            try container.encode(appState, forKey: .appState)
        }
        if !persistedAppStateKeys.isEmpty {
            try container.encode(persistedAppStateKeys, forKey: .persistedAppStateKeys)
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
        if !screens.isEmpty {
            try container.encode(screens, forKey: .screens)
        }
        try container.encodeIfPresent(lifecycle, forKey: .lifecycle)
        if !bindings.isEmpty {
            try container.encode(bindings, forKey: .bindings)
        }
        if !mockServices.isEmpty {
            try container.encode(mockServices, forKey: .mockServices)
        }
        if !mockServerState.isEmpty {
            try container.encode(mockServerState, forKey: .mockServerState)
        }
        if !permissions.isEmpty {
            try container.encode(permissions, forKey: .permissions)
        }
        if !networkDomains.isEmpty {
            try container.encode(networkDomains, forKey: .networkDomains)
        }
        try container.encode(root, forKey: .root)
    }

    /// Resolves named styles (`node.style`, `node.styles`) and `node.inlineStyle` in left-to-right precedence order.
    public func resolvedStyle(for node: AGUINode) -> AGUIStyle {
        resolvedStyle(for: node, store: nil)
    }

    /// Resolves named styles, inline styles, conditional `styleWhen` entries, and interpolated color tokens against `store` and `scope`.
    public func resolvedStyle(
        for node: AGUINode,
        store: AGUIStateStore?,
        scope: AGUIEvaluationScope = .empty
    ) -> AGUIStyle {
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
        if let store, let conditionalStyles = node.styleWhen {
            for conditional in conditionalStyles where store.evaluateCondition(conditional.condition, scope: scope) {
                if let styleName = conditional.style, let named = styles[styleName] {
                    resolved = resolved.merged(with: named)
                }
                if let styleNames = conditional.styles {
                    for name in styleNames {
                        if let named = styles[name] {
                            resolved = resolved.merged(with: named)
                        }
                    }
                }
                if let inline = conditional.inlineStyle {
                    resolved = resolved.merged(with: inline)
                }
            }
        }
        if let store {
            if let fg = resolved.foregroundColor, fg.contains("{{") {
                resolved.foregroundColor = store.interpolate(fg, scope: scope)
            }
            if let bg = resolved.backgroundColor, bg.contains("{{") {
                resolved.backgroundColor = store.interpolate(bg, scope: scope)
            }
            if let border = resolved.borderColor, border.contains("{{") {
                resolved.borderColor = store.interpolate(border, scope: scope)
            }
            if var shadow = resolved.shadow, let shadowColor = shadow.color, shadowColor.contains("{{") {
                shadow.color = store.interpolate(shadowColor, scope: scope)
                resolved.shadow = shadow
            }
        }
        return resolved
    }

    /// Returns a copy of this document with externally resolved blocks merged beneath local declarations
    /// (document-local styles, artifacts, actions, blocks, and screens always take precedence over imported defaults).
    public func applyingResolvedBlocks(_ resolved: AGUIResolvedBlocks) -> AGUIDocument {
        guard !resolved.isEmpty else { return self }
        var copy = self
        if !resolved.styles.isEmpty {
            copy.styles = resolved.styles.merging(styles) { _, local in local }
        }
        if !resolved.artifacts.isEmpty {
            copy.artifacts = resolved.artifacts.merging(artifacts) { _, local in local }
        }
        if !resolved.actions.isEmpty {
            copy.actions = resolved.actions.merging(actions) { _, local in local }
        }
        if !resolved.blocks.isEmpty {
            copy.blocks = resolved.blocks.merging(blocks) { _, local in local }
        }
        if !resolved.screens.isEmpty {
            copy.screens = resolved.screens.merging(screens) { _, local in local }
        }
        return copy
    }

    /// Materializes an embedded screen from `screens[screenId]` into a standalone `AGUIDocument`
    /// with isolated state while inheriting and merging styles, artifacts, blocks, actions, app state metadata, and sibling screens.
    public func makeScreenDocument(screenId: String) -> AGUIDocument? {
        guard let screen = screens[screenId] else { return nil }
        return makeScreenDocument(screen: screen, screenId: screenId)
    }

    /// Materializes a supplied `AGUIScreen` (such as a pre-cached external screen block or remote fragment)
    /// into a standalone `AGUIDocument` inheriting this document's styles, artifacts, blocks, actions, app state, and permissions.
    public func makeScreenDocument(screen: AGUIScreen, screenId: String) -> AGUIDocument {
        AGUIDocument(
            schemaVersion: schemaVersion,
            id: "\(id)#\(screenId)",
            title: screen.title ?? title,
            description: nil,
            icon: icon,
            navigationBarDisplayMode: screen.navigationBarDisplayMode ?? navigationBarDisplayMode,
            overlayOptions: screen.overlayOptions,
            state: screen.state,
            appState: appState,
            persistedAppStateKeys: persistedAppStateKeys,
            styles: styles.merging(screen.styles) { _, screenStyle in screenStyle },
            artifacts: artifacts.merging(screen.artifacts) { _, screenArtifact in screenArtifact },
            blocks: blocks.merging(screen.blocks) { _, screenBlock in screenBlock },
            actions: actions.merging(screen.actions) { _, screenAction in screenAction },
            imports: screen.imports,
            prefetch: screen.prefetch,
            refresh: screen.refresh,
            screens: screens,
            lifecycle: screen.lifecycle,
            bindings: screen.bindings,
            mockServices: mockServices,
            mockServerState: mockServerState,
            permissions: permissions,
            networkDomains: networkDomains,
            root: screen.root
        )
    }
}
