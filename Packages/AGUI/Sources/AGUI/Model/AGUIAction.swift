import Foundation

/// Composable actions triggered by interactive views (such as buttons).
public indirect enum AGUIAction: Codable, Equatable, Sendable {
    case setState(key: String, value: AGUIValue)
    case increment(key: String, amount: AGUIValue?)
    case toggle(key: String)
    case resetState
    case sequence(actions: [AGUIAction])
    case custom(name: String, payload: [String: AGUIValue]?)
    case unknown(type: String)

    private enum CodingKeys: String, CodingKey {
        case type
        case key
        case value
        case amount
        case actions
        case name
        case payload
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)

        switch type {
        case "setState":
            let key = try container.decode(String.self, forKey: .key)
            let value = try container.decode(AGUIValue.self, forKey: .value)
            self = .setState(key: key, value: value)
        case "increment":
            let key = try container.decode(String.self, forKey: .key)
            let amount = try container.decodeIfPresent(AGUIValue.self, forKey: .amount)
            self = .increment(key: key, amount: amount)
        case "toggle":
            let key = try container.decode(String.self, forKey: .key)
            self = .toggle(key: key)
        case "resetState":
            self = .resetState
        case "sequence":
            let actions = try container.decode([AGUIAction].self, forKey: .actions)
            self = .sequence(actions: actions)
        case "custom":
            let name = try container.decode(String.self, forKey: .name)
            let payload = try container.decodeIfPresent([String: AGUIValue].self, forKey: .payload)
            self = .custom(name: name, payload: payload)
        default:
            self = .unknown(type: type)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .setState(let key, let value):
            try container.encode("setState", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encode(value, forKey: .value)
        case .increment(let key, let amount):
            try container.encode("increment", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encodeIfPresent(amount, forKey: .amount)
        case .toggle(let key):
            try container.encode("toggle", forKey: .type)
            try container.encode(key, forKey: .key)
        case .resetState:
            try container.encode("resetState", forKey: .type)
        case .sequence(let actions):
            try container.encode("sequence", forKey: .type)
            try container.encode(actions, forKey: .actions)
        case .custom(let name, let payload):
            try container.encode("custom", forKey: .type)
            try container.encode(name, forKey: .name)
            try container.encodeIfPresent(payload, forKey: .payload)
        case .unknown(let type):
            try container.encode(type, forKey: .type)
        }
    }
}
