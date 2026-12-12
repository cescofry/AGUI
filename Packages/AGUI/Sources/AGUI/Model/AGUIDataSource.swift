import Foundation

/// Controls how incoming remote items are merged into a `dataSource`'s local cache.
public enum AGUIDataSourceMergeStrategy: String, Codable, Equatable, Sendable {
    /// Updates existing items matching `idKey` in place and appends unseen items.
    case upsert
    /// Replaces the local cache array with the incoming remote items.
    case replace
}

/// Optional remote search endpoint paired with a cache-backed `AGUIDataSource`.
public struct AGUIRemoteDataSourceConfig: Codable, Equatable, Sendable {
    public var url: String
    public var method: AGUIHTTPMethod?
    public var headers: [String: String]?
    public var queryParam: String?
    public var data: AGUINavigationData?
    public var encoding: AGUIParameterEncoding?
    public var debounceMs: Int?
    public var minQueryLength: Int?
    public var resultsPath: String?
    public var mergeStrategy: AGUIDataSourceMergeStrategy?
    public var loadingKey: String?
    public var errorKey: String?

    public init(
        url: String,
        method: AGUIHTTPMethod? = nil,
        headers: [String: String]? = nil,
        queryParam: String? = nil,
        data: AGUINavigationData? = nil,
        encoding: AGUIParameterEncoding? = nil,
        debounceMs: Int? = nil,
        minQueryLength: Int? = nil,
        resultsPath: String? = nil,
        mergeStrategy: AGUIDataSourceMergeStrategy? = nil,
        loadingKey: String? = nil,
        errorKey: String? = nil
    ) {
        self.url = url
        self.method = method
        self.headers = headers
        self.queryParam = queryParam
        self.data = data
        self.encoding = encoding
        self.debounceMs = debounceMs
        self.minQueryLength = minQueryLength
        self.resultsPath = resultsPath
        self.mergeStrategy = mergeStrategy
        self.loadingKey = loadingKey
        self.errorKey = errorKey
    }
}

/// Declarative cache-backed data source for `list` / `table` views.
/// Remote search responses merge into `cacheKey`, while displayed rows are always
/// synchronously filtered from the local cache against `queryBind` so slow or out-of-order
/// responses can never desynchronize the UI.
public struct AGUIDataSource: Codable, Equatable, Sendable {
    public var cacheKey: String
    public var idKey: String?
    public var queryBind: String?
    public var filterFields: [String]?
    public var showAllWhenEmpty: Bool?
    public var displayedItemsKey: String?
    public var remote: AGUIRemoteDataSourceConfig?

    public init(
        cacheKey: String,
        idKey: String? = nil,
        queryBind: String? = nil,
        filterFields: [String]? = nil,
        showAllWhenEmpty: Bool? = nil,
        displayedItemsKey: String? = nil,
        remote: AGUIRemoteDataSourceConfig? = nil
    ) {
        self.cacheKey = cacheKey
        self.idKey = idKey
        self.queryBind = queryBind
        self.filterFields = filterFields
        self.showAllWhenEmpty = showAllWhenEmpty
        self.displayedItemsKey = displayedItemsKey
        self.remote = remote
    }
}

public enum AGUIListStyleToken: String, Codable, Equatable, Sendable {
    case automatic
    case plain
    case inset
    case insetGrouped
    case grouped
    case sidebar
}

public enum AGUIRowSeparatorVisibility: String, Codable, Equatable, Sendable {
    case automatic
    case visible
    case hidden
}

/// Swipe accessory action attached to the leading or trailing edge of a `list` row.
public struct AGUISwipeAction: Codable, Equatable, Sendable {
    public var label: String
    public var systemImage: String?
    public var tint: String?
    public var role: AGUIButtonRole?
    public var allowsFullSwipe: Bool?
    public var actions: [AGUIAction]

    public init(
        label: String,
        systemImage: String? = nil,
        tint: String? = nil,
        role: AGUIButtonRole? = nil,
        allowsFullSwipe: Bool? = nil,
        actions: [AGUIAction] = []
    ) {
        self.label = label
        self.systemImage = systemImage
        self.tint = tint
        self.role = role
        self.allowsFullSwipe = allowsFullSwipe
        self.actions = actions
    }

    private enum CodingKeys: String, CodingKey {
        case label
        case systemImage
        case tint
        case role
        case allowsFullSwipe
        case action
        case actions
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.label = try container.decode(String.self, forKey: .label)
        self.systemImage = try container.decodeIfPresent(String.self, forKey: .systemImage)
        self.tint = try container.decodeIfPresent(String.self, forKey: .tint)
        self.role = try container.decodeIfPresent(AGUIButtonRole.self, forKey: .role)
        self.allowsFullSwipe = try container.decodeIfPresent(Bool.self, forKey: .allowsFullSwipe)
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
        try container.encodeIfPresent(systemImage, forKey: .systemImage)
        try container.encodeIfPresent(tint, forKey: .tint)
        try container.encodeIfPresent(role, forKey: .role)
        try container.encodeIfPresent(allowsFullSwipe, forKey: .allowsFullSwipe)
        if actions.count == 1, let first = actions.first {
            try container.encode(first, forKey: .action)
        } else if !actions.isEmpty {
            try container.encode(actions, forKey: .actions)
        }
    }
}

/// Action entry displayed inside a `contextMenu` or `longPressTooltip` popover.
public struct AGUIMenuAction: Codable, Equatable, Sendable {
    public var label: String
    public var systemImage: String?
    public var role: AGUIButtonRole?
    public var actions: [AGUIAction]

    public init(
        label: String,
        systemImage: String? = nil,
        role: AGUIButtonRole? = nil,
        actions: [AGUIAction] = []
    ) {
        self.label = label
        self.systemImage = systemImage
        self.role = role
        self.actions = actions
    }

    private enum CodingKeys: String, CodingKey {
        case label
        case systemImage
        case role
        case action
        case actions
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.label = try container.decode(String.self, forKey: .label)
        self.systemImage = try container.decodeIfPresent(String.self, forKey: .systemImage)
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
        try container.encodeIfPresent(systemImage, forKey: .systemImage)
        try container.encodeIfPresent(role, forKey: .role)
        if actions.count == 1, let first = actions.first {
            try container.encode(first, forKey: .action)
        } else if !actions.isEmpty {
            try container.encode(actions, forKey: .actions)
        }
    }
}

/// Anchored floating tooltip popover opened on long press with quick actions.
public struct AGUILongPressTooltip: Codable, Equatable, Sendable {
    public var title: String?
    public var actions: [AGUIMenuAction]

    public init(title: String? = nil, actions: [AGUIMenuAction]) {
        self.title = title
        self.actions = actions
    }
}
