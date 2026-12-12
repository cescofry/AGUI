import Foundation
import SwiftUI

public enum AGUIScrollAxis: String, Codable, Equatable, Sendable {
    case vertical
    case horizontal

    public var swiftUIAxis: Axis.Set {
        switch self {
        case .vertical: return .vertical
        case .horizontal: return .horizontal
        }
    }
}

public enum AGUIContentMode: String, Codable, Equatable, Sendable {
    case fit
    case fill
}

public enum AGUIImageRenderingMode: String, Codable, Equatable, Sendable {
    case original
    case template

    public var swiftUIRenderingMode: Image.TemplateRenderingMode {
        switch self {
        case .original: return .original
        case .template: return .template
        }
    }
}

public enum AGUIButtonRole: String, Codable, Equatable, Sendable {
    case destructive
    case cancel

    public var swiftUIRole: ButtonRole {
        switch self {
        case .destructive: return .destructive
        case .cancel: return .cancel
        }
    }
}

public enum AGUIToggleStyleToken: String, Codable, Equatable, Sendable {
    case automatic
    case `switch`
    case button
}

public enum AGUITextFieldStyleToken: String, Codable, Equatable, Sendable {
    case automatic
    case plain
    case roundedBorder
}

public enum AGUIKeyboardType: String, Codable, Equatable, Sendable {
    case `default`
    case email
    case number
    case decimal
    case url
    case phone
}

public enum AGUIAutocapitalization: String, Codable, Equatable, Sendable {
    case sentences
    case words
    case characters
    case never
}

public enum AGUISubmitLabel: String, Codable, Equatable, Sendable {
    case done
    case go
    case send
    case search
    case next
    case `continue`
    case `return`

    public var swiftUISubmitLabel: SubmitLabel {
        switch self {
        case .done: return .done
        case .go: return .go
        case .send: return .send
        case .search: return .search
        case .next: return .next
        case .continue: return .continue
        case .return: return .return
        }
    }
}

public enum AGUIPickerStyleToken: String, Codable, Equatable, Sendable {
    case automatic
    case menu
    case segmented
    case wheel
    case inline
}

/// An option presented by a `picker` view.
/// Decodes either a plain string (used for both `label` and `value`) or an object `{ "label", "value", "systemImage" }`.
public struct AGUIPickerOption: Codable, Equatable, Identifiable, Sendable {
    public var id: String { value }
    public var label: String
    public var value: String
    public var systemImage: String?

    public init(label: String, value: String? = nil, systemImage: String? = nil) {
        self.label = label
        self.value = value ?? label
        self.systemImage = systemImage
    }

    private enum CodingKeys: String, CodingKey {
        case label
        case value
        case systemImage
    }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let raw = try? single.decode(String.self) {
            self.init(label: raw, value: raw, systemImage: nil)
            return
        }

        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedValue = try container.decodeIfPresent(String.self, forKey: .value)
        let decodedLabel = try container.decodeIfPresent(String.self, forKey: .label)
        guard let resolvedValue = decodedValue ?? decodedLabel else {
            throw DecodingError.keyNotFound(
                CodingKeys.value,
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "AGUIPickerOption requires a 'value' or 'label'."
                )
            )
        }
        self.init(
            label: decodedLabel ?? resolvedValue,
            value: resolvedValue,
            systemImage: try container.decodeIfPresent(String.self, forKey: .systemImage)
        )
    }

    public func encode(to encoder: Encoder) throws {
        if label == value && systemImage == nil {
            var single = encoder.singleValueContainer()
            try single.encode(value)
        } else {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(label, forKey: .label)
            try container.encode(value, forKey: .value)
            try container.encodeIfPresent(systemImage, forKey: .systemImage)
        }
    }

    /// Converts a dynamic state array of strings or `{ label, value, systemImage }` objects into picker options.
    public static func fromStateValues(_ values: [AGUIValue]) -> [AGUIPickerOption] {
        values.compactMap { item -> AGUIPickerOption? in
            switch item {
            case .string(let text):
                return AGUIPickerOption(label: text, value: text)
            case .int(let number):
                let str = String(number)
                return AGUIPickerOption(label: str, value: str)
            case .double:
                let str = item.displayString
                return AGUIPickerOption(label: str, value: str)
            case .object(let dict):
                let valueStr = dict["value"]?.stringValue ?? dict["value"]?.displayString
                let labelStr = dict["label"]?.stringValue ?? dict["label"]?.displayString
                guard let resolvedValue = valueStr ?? labelStr else { return nil }
                return AGUIPickerOption(
                    label: labelStr ?? resolvedValue,
                    value: resolvedValue,
                    systemImage: dict["systemImage"]?.stringValue
                )
            case .bool, .null, .array:
                return nil
            }
        }
    }
}

public enum AGUIDatePickerComponent: String, Codable, Equatable, Hashable, Sendable {
    case date
    case hourAndMinute

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        switch raw {
        case "date":
            self = .date
        case "hourAndMinute", "time":
            self = .hourAndMinute
        default:
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported AGUIDatePickerComponent '\(raw)'. Expected 'date' or 'hourAndMinute'."
            )
        }
    }

    public static func swiftUIComponents(from list: [AGUIDatePickerComponent]?) -> DatePickerComponents {
        guard let list, !list.isEmpty else {
            return [.date, .hourAndMinute]
        }
        var result: DatePickerComponents = []
        for component in list {
            switch component {
            case .date:
                result.insert(.date)
            case .hourAndMinute:
                result.insert(.hourAndMinute)
            }
        }
        return result.isEmpty ? [.date, .hourAndMinute] : result
    }
}

public enum AGUIDatePickerStyleToken: String, Codable, Equatable, Sendable {
    case automatic
    case compact
    case graphical
    case wheel
}

public enum AGUIProgressStyleToken: String, Codable, Equatable, Sendable {
    case automatic
    case linear
    case circular
}
