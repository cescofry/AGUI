import Foundation

/// Declares an external or embedded asset required by views in an AGUI document.
public struct AGUIArtifact: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Equatable, Sendable {
        case image
        case document
        case pdf
        case link
    }

    public enum Source: Codable, Equatable, Sendable {
        case sfSymbol(name: String)
        case bundle(name: String)
        case base64(data: String)
        case url(url: String)
        case unknown(type: String)

        private enum CodingKeys: String, CodingKey {
            case type
            case name
            case data
            case url
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            let type = try container.decode(String.self, forKey: .type)
            switch type {
            case "sfSymbol":
                self = .sfSymbol(name: try container.decode(String.self, forKey: .name))
            case "bundle":
                self = .bundle(name: try container.decode(String.self, forKey: .name))
            case "base64":
                self = .base64(data: try container.decode(String.self, forKey: .data))
            case "url":
                self = .url(url: try container.decode(String.self, forKey: .url))
            default:
                self = .unknown(type: type)
            }
        }

        public func encode(to encoder: Encoder) throws {
            var container = encoder.container(keyedBy: CodingKeys.self)
            switch self {
            case .sfSymbol(let name):
                try container.encode("sfSymbol", forKey: .type)
                try container.encode(name, forKey: .name)
            case .bundle(let name):
                try container.encode("bundle", forKey: .type)
                try container.encode(name, forKey: .name)
            case .base64(let data):
                try container.encode("base64", forKey: .type)
                try container.encode(data, forKey: .data)
            case .url(let url):
                try container.encode("url", forKey: .type)
                try container.encode(url, forKey: .url)
            case .unknown(let type):
                try container.encode(type, forKey: .type)
            }
        }
    }

    public var kind: Kind
    public var source: Source

    public init(kind: Kind, source: Source) {
        self.kind = kind
        self.source = source
    }
}
