import Foundation

/// Capabilities that an AGUI mini-app can declare and request on a per-mini-app basis.
public enum AGUIPermissionType: String, Codable, Equatable, Hashable, CaseIterable, Sendable {
    case locationWhenInUse

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        switch raw {
        case "locationWhenInUse", "location":
            self = .locationWhenInUse
        default:
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported AGUIPermissionType '\(raw)'. Expected 'locationWhenInUse'."
            )
        }
    }

    public var displayTitle: String {
        switch self {
        case .locationWhenInUse:
            return "Location"
        }
    }

    public var systemImage: String {
        switch self {
        case .locationWhenInUse:
            return "location.fill"
        }
    }
}

/// Manifest declaration explaining why a mini-app requests a permission.
public struct AGUIPermissionDeclaration: Codable, Equatable, Hashable, Sendable {
    public var type: AGUIPermissionType
    public var purpose: String

    public init(type: AGUIPermissionType, purpose: String) {
        self.type = type
        self.purpose = purpose
    }
}

/// Authorization state for either a mini-app grant or the underlying OS permission.
public enum AGUIPermissionStatus: String, Codable, Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
    case restricted

    public var isAuthorized: Bool {
        self == .authorized
    }
}
