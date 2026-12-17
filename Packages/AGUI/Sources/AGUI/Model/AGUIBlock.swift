import Foundation

/// Kind of reusable external AGUI block referenced via `imports` or `prefetch`.
public enum AGUIBlockKind: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case styles
    case artifacts
    case actions
    case node
    case screen
}

/// Scheduling priority for external block resolution and background `prefetch` hints.
public enum AGUIBlockPriority: String, Codable, Equatable, Hashable, Sendable {
    case high
    case normal
    case low

    public var sortRank: Int {
        switch self {
        case .high: return 0
        case .normal: return 1
        case .low: return 2
        }
    }
}

/// Reference to an externally hosted, cacheable AGUI block (`styles`, `artifacts`, `actions`, `node`, or `screen`).
public struct AGUIBlockReference: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String
    public var kind: AGUIBlockKind
    public var url: String
    public var hash: String?
    public var version: String?
    public var priority: AGUIBlockPriority?
    public var headers: [String: String]?

    public init(
        id: String,
        kind: AGUIBlockKind,
        url: String,
        hash: String? = nil,
        version: String? = nil,
        priority: AGUIBlockPriority? = nil,
        headers: [String: String]? = nil
    ) {
        self.id = id
        self.kind = kind
        self.url = url
        self.hash = hash
        self.version = version
        self.priority = priority
        self.headers = headers
    }

    /// Effective version token (`hash` takes precedence over `version`) used for immutable cache keying.
    public var effectiveVersion: String? {
        if let hash = hash?.trimmingCharacters(in: .whitespacesAndNewlines), !hash.isEmpty {
            return hash
        }
        if let version = version?.trimmingCharacters(in: .whitespacesAndNewlines), !version.isEmpty {
            return version
        }
        return nil
    }

    /// Compact identifier advertised in `X-AGUI-Cached-Blocks` headers (e.g. `taxi-theme@v3`).
    public var cacheToken: String {
        if let effectiveVersion {
            return "\(id)@\(effectiveVersion)"
        }
        return id
    }
}

/// Errors thrown while decoding or validating external AGUI blocks.
public enum AGUIBlockError: LocalizedError, Equatable, Sendable {
    case kindMismatch(expected: AGUIBlockKind, actual: AGUIBlockKind)
    case integrityMismatch(blockId: String, expected: String, actual: String)
    case decodingFailed(blockId: String, message: String)

    public var errorDescription: String? {
        switch self {
        case .kindMismatch(let expected, let actual):
            return "External block kind mismatch: expected '\(expected.rawValue)', got '\(actual.rawValue)'."
        case .integrityMismatch(let blockId, let expected, let actual):
            return "External block '\(blockId)' failed integrity check: expected '\(expected)', got '\(actual)'."
        case .decodingFailed(let blockId, let message):
            return "Failed to decode external block '\(blockId)': \(message)"
        }
    }
}

/// Decoded payload of an external AGUI block.
public enum AGUIBlockPayload: Equatable, Sendable {
    case styles([String: AGUIStyle])
    case artifacts([String: AGUIArtifact])
    case actions([String: [AGUIAction]])
    case node(AGUINode)
    case screen(AGUIScreen)

    public var kind: AGUIBlockKind {
        switch self {
        case .styles: return .styles
        case .artifacts: return .artifacts
        case .actions: return .actions
        case .node: return .node
        case .screen: return .screen
        }
    }

    /// Decodes a standalone block JSON payload in either wrapped envelope format
    /// (`{ "kind": "styles", "styles": { ... } }`) or direct unwrapped format (`{ "card": { ... } }`).
    public static func decode(
        from data: Data,
        expectedKind: AGUIBlockKind,
        blockId: String = "unknown"
    ) throws -> AGUIBlockPayload {
        let decoder = JSONDecoder()

        // Inspect optional envelope metadata (`kind`, `blockVersion`, `id`, `version`).
        if let header = try? decoder.decode(EnvelopeHeader.self, from: data),
           let declaredKind = header.kind,
           declaredKind != expectedKind {
            throw AGUIBlockError.kindMismatch(expected: expectedKind, actual: declaredKind)
        }

        do {
            switch expectedKind {
            case .styles:
                if let wrapped = try? decoder.decode(StylesEnvelope.self, from: data),
                   wrapped.isEnvelope {
                    return .styles(wrapped.styles)
                }
                let direct = try decoder.decode([String: AGUIStyle].self, from: data)
                return .styles(direct)

            case .artifacts:
                if let wrapped = try? decoder.decode(ArtifactsEnvelope.self, from: data),
                   wrapped.isEnvelope {
                    return .artifacts(wrapped.artifacts)
                }
                let direct = try decoder.decode([String: AGUIArtifact].self, from: data)
                return .artifacts(direct)

            case .actions:
                if let wrapped = try? decoder.decode(ActionsEnvelope.self, from: data),
                   wrapped.isEnvelope {
                    return .actions(wrapped.actions.map)
                }
                let direct = try decoder.decode(AGUINamedActionMap.self, from: data)
                return .actions(direct.map)

            case .node:
                if let wrapped = try? decoder.decode(NodeEnvelope.self, from: data),
                   wrapped.isEnvelope {
                    return .node(wrapped.node)
                }
                let direct = try decoder.decode(AGUINode.self, from: data)
                return .node(direct)

            case .screen:
                if let wrapped = try? decoder.decode(ScreenEnvelope.self, from: data),
                   wrapped.isEnvelope {
                    return .screen(wrapped.screen)
                }
                let direct = try decoder.decode(AGUIScreen.self, from: data)
                return .screen(direct)
            }
        } catch let blockError as AGUIBlockError {
            throw blockError
        } catch {
            throw AGUIBlockError.decodingFailed(blockId: blockId, message: error.localizedDescription)
        }
    }

    private struct EnvelopeHeader: Decodable {
        let kind: AGUIBlockKind?
    }

    private struct StylesEnvelope: Decodable {
        let blockVersion: String?
        let id: String?
        let kind: AGUIBlockKind?
        let version: String?
        let styles: [String: AGUIStyle]

        var isEnvelope: Bool {
            kind == .styles || blockVersion != nil || id != nil || version != nil
        }
    }

    private struct ArtifactsEnvelope: Decodable {
        let blockVersion: String?
        let id: String?
        let kind: AGUIBlockKind?
        let version: String?
        let artifacts: [String: AGUIArtifact]

        var isEnvelope: Bool {
            kind == .artifacts || blockVersion != nil || id != nil || version != nil
        }
    }

    private struct ActionsEnvelope: Decodable {
        let blockVersion: String?
        let id: String?
        let kind: AGUIBlockKind?
        let version: String?
        let actions: AGUINamedActionMap

        var isEnvelope: Bool {
            kind == .actions || blockVersion != nil || id != nil || version != nil
        }
    }

    private struct NodeEnvelope: Decodable {
        let blockVersion: String?
        let id: String?
        let kind: AGUIBlockKind?
        let version: String?
        let type: String?
        let node: AGUINode

        var isEnvelope: Bool {
            type == nil && (kind == .node || blockVersion != nil || id != nil || version != nil)
        }
    }

    private struct ScreenEnvelope: Decodable {
        let blockVersion: String?
        let id: String?
        let kind: AGUIBlockKind?
        let version: String?
        let root: AGUINode?
        let screen: AGUIScreen

        var isEnvelope: Bool {
            root == nil && (kind == .screen || blockVersion != nil || id != nil || version != nil)
        }
    }
}

/// Aggregated external blocks resolved for a document or screen.
/// Merged beneath document-local declarations so local overrides always win.
public struct AGUIResolvedBlocks: Equatable, Sendable {
    public var styles: [String: AGUIStyle]
    public var artifacts: [String: AGUIArtifact]
    public var actions: [String: [AGUIAction]]
    public var blocks: [String: AGUINode]
    public var screens: [String: AGUIScreen]

    public static let empty = AGUIResolvedBlocks()

    public init(
        styles: [String: AGUIStyle] = [:],
        artifacts: [String: AGUIArtifact] = [:],
        actions: [String: [AGUIAction]] = [:],
        blocks: [String: AGUINode] = [:],
        screens: [String: AGUIScreen] = [:]
    ) {
        self.styles = styles
        self.artifacts = artifacts
        self.actions = actions
        self.blocks = blocks
        self.screens = screens
    }

    public var isEmpty: Bool {
        styles.isEmpty && artifacts.isEmpty && actions.isEmpty && blocks.isEmpty && screens.isEmpty
    }

    public mutating func merge(_ payload: AGUIBlockPayload, id: String) {
        switch payload {
        case .styles(let imported):
            styles.merge(imported) { _, newer in newer }
        case .artifacts(let imported):
            artifacts.merge(imported) { _, newer in newer }
        case .actions(let imported):
            actions.merge(imported) { _, newer in newer }
        case .node(let node):
            blocks[id] = node
        case .screen(let screen):
            screens[id] = screen
        }
    }
}

/// Codable wrapper for `[String: [AGUIAction]]` allowing each named macro value to be
/// encoded/decoded as either a single `AGUIAction` object or an `[AGUIAction]` array.
public struct AGUINamedActionMap: Codable, Equatable, Sendable {
    public var map: [String: [AGUIAction]]

    public init(_ map: [String: [AGUIAction]] = [:]) {
        self.map = map
    }

    private struct DynamicKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init?(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: DynamicKey.self)
        var decoded: [String: [AGUIAction]] = [:]
        for key in container.allKeys {
            if let list = try? container.decode([AGUIAction].self, forKey: key) {
                decoded[key.stringValue] = list
            } else if let single = try? container.decode(AGUIAction.self, forKey: key) {
                decoded[key.stringValue] = [single]
            } else {
                decoded[key.stringValue] = try container.decode([AGUIAction].self, forKey: key)
            }
        }
        self.map = decoded
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: DynamicKey.self)
        for (name, actions) in map {
            guard let key = DynamicKey(stringValue: name) else { continue }
            if actions.count == 1, let first = actions.first {
                try container.encode(first, forKey: key)
            } else {
                try container.encode(actions, forKey: key)
            }
        }
    }
}
