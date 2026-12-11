import Foundation

/// A reactive state binder declared on an `AGUIDocument` or `AGUIScreen`.
/// Automatically evaluates after `willActivate` and whenever any of its `inputs` change value.
public enum AGUIBinding: Codable, Equatable, Sendable {
    case javascript(
        id: String?,
        inputs: [String],
        script: String,
        output: String?
    )
    case unknown(type: String)

    private enum CodingKeys: String, CodingKey {
        case type
        case id
        case inputs
        case script
        case output
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decodeIfPresent(String.self, forKey: .type) ?? "javascript"

        switch type {
        case "javascript", "js":
            let id = try container.decodeIfPresent(String.self, forKey: .id)
            let inputs = try container.decodeIfPresent([String].self, forKey: .inputs) ?? []
            let script = try container.decode(String.self, forKey: .script)
            let output = try container.decodeIfPresent(String.self, forKey: .output)
            self = .javascript(id: id, inputs: inputs, script: script, output: output)

        default:
            self = .unknown(type: type)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .javascript(let id, let inputs, let script, let output):
            try container.encode("javascript", forKey: .type)
            try container.encodeIfPresent(id, forKey: .id)
            try container.encode(inputs, forKey: .inputs)
            try container.encode(script, forKey: .script)
            try container.encodeIfPresent(output, forKey: .output)

        case .unknown(let type):
            try container.encode(type, forKey: .type)
        }
    }
}
