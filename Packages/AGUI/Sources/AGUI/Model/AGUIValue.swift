import Foundation
#if canImport(CoreFoundation)
import CoreFoundation
#endif

/// A typed JSON-compatible value stored in an AGUI document's state, action payload, or network parameters.
public enum AGUIValue: Codable, Equatable, Hashable, Sendable {
    case null
    case string(String)
    case int(Int)
    case double(Double)
    case bool(Bool)
    case array([AGUIValue])
    case object([String: AGUIValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let boolValue = try? container.decode(Bool.self) {
            self = .bool(boolValue)
        } else if let intValue = try? container.decode(Int.self) {
            self = .int(intValue)
        } else if let doubleValue = try? container.decode(Double.self) {
            self = .double(doubleValue)
        } else if let stringValue = try? container.decode(String.self) {
            self = .string(stringValue)
        } else if let arrayValue = try? container.decode([AGUIValue].self) {
            self = .array(arrayValue)
        } else if let objectValue = try? container.decode([String: AGUIValue].self) {
            self = .object(objectValue)
        } else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported AGUIValue type. Expected null, bool, int, double, string, array, or object."
            )
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null:
            try container.encodeNil()
        case .string(let value):
            try container.encode(value)
        case .int(let value):
            try container.encode(value)
        case .double(let value):
            try container.encode(value)
        case .bool(let value):
            try container.encode(value)
        case .array(let value):
            try container.encode(value)
        case .object(let value):
            try container.encode(value)
        }
    }

    public var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var intValue: Int? {
        switch self {
        case .int(let value):
            return value
        case .double(let value):
            guard value.isFinite else { return nil }
            return Int(value)
        default:
            return nil
        }
    }

    public var doubleValue: Double? {
        switch self {
        case .double(let value):
            return value
        case .int(let value):
            return Double(value)
        default:
            return nil
        }
    }

    public var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    public var arrayValue: [AGUIValue]? {
        if case .array(let value) = self { return value }
        return nil
    }

    public var objectValue: [String: AGUIValue]? {
        if case .object(let value) = self { return value }
        return nil
    }

    public var isTruthy: Bool {
        switch self {
        case .null:
            return false
        case .bool(let value):
            return value
        case .int(let value):
            return value != 0
        case .double(let value):
            return value != 0 && !value.isNaN
        case .string(let value):
            return !value.isEmpty
        case .array(let value):
            return !value.isEmpty
        case .object(let value):
            return !value.isEmpty
        }
    }

    public var displayString: String {
        switch self {
        case .null:
            return ""
        case .string(let value):
            return value
        case .int(let value):
            return String(value)
        case .double(let value):
            if value.isFinite,
               value.rounded() == value,
               value >= Double(Int.min),
               value < Double(Int.max) {
                return String(Int(value))
            }
            return String(value)
        case .bool(let value):
            return value ? "true" : "false"
        case .array, .object:
            return jsonString(sortedKeys: true) ?? ""
        }
    }

    /// Looks up a nested value using a dot-separated path such as `"user.address.city"` or `"items.0.name"`.
    public func value(atPath path: String) -> AGUIValue? {
        let components = path.split(separator: ".", omittingEmptySubsequences: false)
        guard !components.isEmpty else { return nil }
        return value(atPathComponents: components[...])
    }

    /// Traverses nested objects and arrays along the given path segments.
    public func value(atPathComponents components: ArraySlice<Substring>) -> AGUIValue? {
        guard let head = components.first else {
            return self
        }
        let segment = String(head)
        let tail = components.dropFirst()

        switch self {
        case .object(let dict):
            guard let next = dict[segment] else { return nil }
            return next.value(atPathComponents: tail)
        case .array(let elements):
            guard let index = Int(segment), elements.indices.contains(index) else { return nil }
            return elements[index].value(atPathComponents: tail)
        default:
            return nil
        }
    }

    /// Encodes this value to compact JSON data.
    public func jsonData(sortedKeys: Bool = true) throws -> Data {
        let encoder = JSONEncoder()
        if sortedKeys {
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        } else {
            encoder.outputFormatting = [.withoutEscapingSlashes]
        }
        return try encoder.encode(self)
    }

    /// Encodes this value to a compact UTF-8 JSON string.
    public func jsonString(sortedKeys: Bool = true) -> String? {
        guard let data = try? jsonData(sortedKeys: sortedKeys) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Converts this value into a Foundation JSON-compatible object (`NSNull`, `String`, `Int`, `Double`, `Bool`, `[Any]`, `[String: Any]`).
    public func toJSONObject() -> Any {
        switch self {
        case .null:
            return NSNull()
        case .string(let value):
            return value
        case .int(let value):
            return value
        case .double(let value):
            return value
        case .bool(let value):
            return value
        case .array(let elements):
            return elements.map { $0.toJSONObject() }
        case .object(let dictionary):
            return dictionary.mapValues { $0.toJSONObject() }
        }
    }

    /// Converts a Foundation JSON or JavaScriptCore bridged object into an `AGUIValue`.
    public static func fromJSONObject(_ raw: Any?) -> AGUIValue? {
        guard let raw else { return .null }
        if raw is NSNull {
            return .null
        }
        if let existing = raw as? AGUIValue {
            return existing
        }
        if let string = raw as? String {
            return .string(string)
        }
        if let number = raw as? NSNumber {
            #if canImport(CoreFoundation)
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return .bool(number.boolValue)
            }
            #else
            if type(of: number) == type(of: NSNumber(value: true)) {
                return .bool(number.boolValue)
            }
            #endif
            let objCType = String(cString: number.objCType)
            if objCType == "f" || objCType == "d" {
                let doubleValue = number.doubleValue
                guard doubleValue.isFinite else { return .null }
                return .double(doubleValue)
            }
            return .int(number.intValue)
        }
        if let array = raw as? [Any] {
            var converted: [AGUIValue] = []
            converted.reserveCapacity(array.count)
            for item in array {
                guard let value = fromJSONObject(item) else { return nil }
                converted.append(value)
            }
            return .array(converted)
        }
        if let dictionary = raw as? [String: Any] {
            var converted: [String: AGUIValue] = [:]
            converted.reserveCapacity(dictionary.count)
            for (key, item) in dictionary {
                guard let value = fromJSONObject(item) else { return nil }
                converted[key] = value
            }
            return .object(converted)
        }
        return nil
    }
}
