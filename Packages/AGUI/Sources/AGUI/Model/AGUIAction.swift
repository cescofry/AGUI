import Foundation

/// Composable actions triggered by interactive views, lifecycle hooks, timers, or JavaScript binders.
public indirect enum AGUIAction: Codable, Equatable, Sendable {
    case setState(key: String, value: AGUIValue)
    case setAppState(key: String, value: AGUIValue)
    case removeAppState(key: String)
    case increment(key: String, amount: AGUIValue?)
    case toggle(key: String)
    case resetState
    case sequence(actions: [AGUIAction])
    case navigate(
        presentation: AGUINavigationPresentation,
        destination: AGUINavigationDestination,
        data: AGUINavigationData?
    )
    case pop
    case dismiss
    case popToRoot
    case startTimer(id: String, interval: Double, repeats: Bool, actions: [AGUIAction])
    case cancelTimer(id: String)
    case javascript(id: String?, inputs: [String]?, script: String, output: String?)
    case custom(name: String, payload: [String: AGUIValue]?)
    case unknown(type: String)

    private enum CodingKeys: String, CodingKey {
        case type
        case key
        case value
        case amount
        case action
        case actions
        case name
        case payload
        case presentation
        case destination
        case data
        case id
        case interval
        case delay
        case repeats
        case inputs
        case script
        case output
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decode(String.self, forKey: .type)

        switch type {
        case "setState":
            let key = try container.decode(String.self, forKey: .key)
            let value = try container.decode(AGUIValue.self, forKey: .value)
            self = .setState(key: key, value: value)

        case "setAppState":
            let key = try container.decode(String.self, forKey: .key)
            let value = try container.decode(AGUIValue.self, forKey: .value)
            self = .setAppState(key: key, value: value)

        case "removeAppState":
            let key = try container.decode(String.self, forKey: .key)
            self = .removeAppState(key: key)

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

        case "navigate":
            let presentation = try container.decodeIfPresent(AGUINavigationPresentation.self, forKey: .presentation) ?? .push
            let destination = try container.decode(AGUINavigationDestination.self, forKey: .destination)
            let data = try container.decodeIfPresent(AGUINavigationData.self, forKey: .data)
            self = .navigate(presentation: presentation, destination: destination, data: data)

        case "pop":
            self = .pop

        case "dismiss":
            self = .dismiss

        case "popToRoot":
            self = .popToRoot

        case "startTimer":
            let id = try container.decode(String.self, forKey: .id)
            let intervalValue = try container.decodeIfPresent(Double.self, forKey: .interval)
                ?? container.decodeIfPresent(Double.self, forKey: .delay)
            guard let interval = intervalValue else {
                throw DecodingError.keyNotFound(
                    CodingKeys.interval,
                    DecodingError.Context(
                        codingPath: decoder.codingPath,
                        debugDescription: "startTimer action requires 'interval' or 'delay'."
                    )
                )
            }
            let repeats = try container.decodeIfPresent(Bool.self, forKey: .repeats) ?? false
            var resolvedActions: [AGUIAction] = []
            if let single = try container.decodeIfPresent(AGUIAction.self, forKey: .action) {
                resolvedActions.append(single)
            }
            if let multiple = try container.decodeIfPresent([AGUIAction].self, forKey: .actions) {
                resolvedActions.append(contentsOf: multiple)
            }
            self = .startTimer(id: id, interval: interval, repeats: repeats, actions: resolvedActions)

        case "cancelTimer":
            let id = try container.decode(String.self, forKey: .id)
            self = .cancelTimer(id: id)

        case "javascript", "js":
            let id = try container.decodeIfPresent(String.self, forKey: .id)
            let inputs = try container.decodeIfPresent([String].self, forKey: .inputs)
            let script = try container.decode(String.self, forKey: .script)
            let output = try container.decodeIfPresent(String.self, forKey: .output)
            self = .javascript(id: id, inputs: inputs, script: script, output: output)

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

        case .setAppState(let key, let value):
            try container.encode("setAppState", forKey: .type)
            try container.encode(key, forKey: .key)
            try container.encode(value, forKey: .value)

        case .removeAppState(let key):
            try container.encode("removeAppState", forKey: .type)
            try container.encode(key, forKey: .key)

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

        case .navigate(let presentation, let destination, let data):
            try container.encode("navigate", forKey: .type)
            try container.encode(presentation, forKey: .presentation)
            try container.encode(destination, forKey: .destination)
            try container.encodeIfPresent(data, forKey: .data)

        case .pop:
            try container.encode("pop", forKey: .type)

        case .dismiss:
            try container.encode("dismiss", forKey: .type)

        case .popToRoot:
            try container.encode("popToRoot", forKey: .type)

        case .startTimer(let id, let interval, let repeats, let actions):
            try container.encode("startTimer", forKey: .type)
            try container.encode(id, forKey: .id)
            try container.encode(interval, forKey: .interval)
            try container.encode(repeats, forKey: .repeats)
            if actions.count == 1, let first = actions.first {
                try container.encode(first, forKey: .action)
            } else {
                try container.encode(actions, forKey: .actions)
            }

        case .cancelTimer(let id):
            try container.encode("cancelTimer", forKey: .type)
            try container.encode(id, forKey: .id)

        case .javascript(let id, let inputs, let script, let output):
            try container.encode("javascript", forKey: .type)
            try container.encodeIfPresent(id, forKey: .id)
            try container.encodeIfPresent(inputs, forKey: .inputs)
            try container.encode(script, forKey: .script)
            try container.encodeIfPresent(output, forKey: .output)

        case .custom(let name, let payload):
            try container.encode("custom", forKey: .type)
            try container.encode(name, forKey: .name)
            try container.encodeIfPresent(payload, forKey: .payload)

        case .unknown(let type):
            try container.encode(type, forKey: .type)
        }
    }
}
