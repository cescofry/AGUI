import Foundation

/// Lightweight scoped key-value overlay (such as `$item` and `$index` inside a `list` row)
/// evaluated ahead of screen and app state without mutating the parent `AGUIStateStore`.
public struct AGUIEvaluationScope: Equatable, Sendable {
    public var values: [String: AGUIValue]

    public init(values: [String: AGUIValue] = [:]) {
        self.values = values
    }

    public static let empty = AGUIEvaluationScope()

    public static func item(_ value: AGUIValue, index: Int) -> AGUIEvaluationScope {
        AGUIEvaluationScope(values: [
            "$item": value,
            "$index": .int(index)
        ])
    }

    public static func props(_ values: [String: AGUIValue]) -> AGUIEvaluationScope {
        guard !values.isEmpty else { return .empty }
        return AGUIEvaluationScope(values: ["$props": .object(values)])
    }

    public static func params(_ values: [String: AGUIValue]) -> AGUIEvaluationScope {
        guard !values.isEmpty else { return .empty }
        return AGUIEvaluationScope(values: ["$params": .object(values)])
    }

    public var isEmpty: Bool {
        values.isEmpty
    }

    public func value(forPath path: String) -> AGUIValue? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let direct = values[trimmed] {
            return direct
        }
        let segments = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard let head = segments.first, let root = values[String(head)] else {
            return nil
        }
        let tail = segments.dropFirst()
        return tail.isEmpty ? root : root.value(atPathComponents: tail)
    }

    public func merging(_ other: AGUIEvaluationScope) -> AGUIEvaluationScope {
        if other.isEmpty { return self }
        if isEmpty { return other }
        return AGUIEvaluationScope(values: values.merging(other.values) { _, newer in newer })
    }
}
