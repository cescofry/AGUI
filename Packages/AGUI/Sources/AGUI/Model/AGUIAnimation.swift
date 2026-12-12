import Foundation
import SwiftUI

/// Declarative animation curve token resolved into native SwiftUI animations.
public enum AGUIAnimationCurve: String, Codable, Equatable, Hashable, Sendable {
    case spring
    case snappy
    case smooth
    case easeInOut
    case easeOut
    case easeIn
    case linear
}

/// Declarative animation specification that decodes either a plain curve string (`"spring"`)
/// or a parameterised object (`{ "type": "spring", "duration": 0.35, "bounce": 0.15 }`).
public struct AGUIAnimation: Codable, Equatable, Hashable, Sendable {
    public var type: AGUIAnimationCurve
    public var duration: Double?
    public var bounce: Double?

    public init(
        type: AGUIAnimationCurve = .spring,
        duration: Double? = nil,
        bounce: Double? = nil
    ) {
        self.type = type
        self.duration = duration
        self.bounce = bounce
    }

    private enum CodingKeys: String, CodingKey {
        case type
        case duration
        case bounce
    }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let curve = try? single.decode(AGUIAnimationCurve.self) {
            self.init(type: curve)
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let type = try container.decodeIfPresent(AGUIAnimationCurve.self, forKey: .type) ?? .spring
        let duration = try container.decodeIfPresent(Double.self, forKey: .duration)
        let bounce = try container.decodeIfPresent(Double.self, forKey: .bounce)
        self.init(type: type, duration: duration, bounce: bounce)
    }

    public func encode(to encoder: Encoder) throws {
        if duration == nil && bounce == nil {
            var single = encoder.singleValueContainer()
            try single.encode(type)
        } else {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(type, forKey: .type)
            try container.encodeIfPresent(duration, forKey: .duration)
            try container.encodeIfPresent(bounce, forKey: .bounce)
        }
    }

    public var swiftUIAnimation: Animation {
        let clampedDuration = duration.map { max($0, 0.01) }
        switch type {
        case .spring:
            return .spring(duration: clampedDuration ?? 0.36, bounce: bounce ?? 0.12)
        case .snappy:
            return .snappy(duration: clampedDuration ?? 0.3, extraBounce: bounce ?? 0.0)
        case .smooth:
            return .smooth(duration: clampedDuration ?? 0.35, extraBounce: bounce ?? 0.0)
        case .easeInOut:
            return .easeInOut(duration: clampedDuration ?? 0.28)
        case .easeOut:
            return .easeOut(duration: clampedDuration ?? 0.28)
        case .easeIn:
            return .easeIn(duration: clampedDuration ?? 0.28)
        case .linear:
            return .linear(duration: clampedDuration ?? 0.28)
        }
    }
}

/// Declarative insertion/removal transition token resolved into `SwiftUI.AnyTransition`.
public enum AGUITransitionKind: String, Codable, Equatable, Hashable, Sendable {
    case opacity
    case scale
    case slide
    case moveBottom
    case moveTop
    case moveLeading
    case moveTrailing
    case identity
}

/// Declarative transition specification decoding either a string (`"moveBottom"`) or `{ "type": "scale" }`.
public struct AGUITransition: Codable, Equatable, Hashable, Sendable {
    public var type: AGUITransitionKind

    public init(type: AGUITransitionKind = .opacity) {
        self.type = type
    }

    private enum CodingKeys: String, CodingKey {
        case type
    }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let kind = try? single.decode(AGUITransitionKind.self) {
            self.init(type: kind)
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try container.decode(AGUITransitionKind.self, forKey: .type)
        self.init(type: kind)
    }

    public func encode(to encoder: Encoder) throws {
        var single = encoder.singleValueContainer()
        try single.encode(type)
    }

    public var swiftUITransition: AnyTransition {
        switch type {
        case .opacity:
            return .opacity
        case .scale:
            return .scale(scale: 0.92).combined(with: .opacity)
        case .slide:
            return .slide
        case .moveBottom:
            return .move(edge: .bottom).combined(with: .opacity)
        case .moveTop:
            return .move(edge: .top).combined(with: .opacity)
        case .moveLeading:
            return .move(edge: .leading).combined(with: .opacity)
        case .moveTrailing:
            return .move(edge: .trailing).combined(with: .opacity)
        case .identity:
            return .identity
        }
    }
}

/// Visual and behavioral options for a screen presented via `presentation: "overlay"`.
public struct AGUIOverlayOptions: Codable, Equatable, Hashable, Sendable {
    public var backdropDimming: Double?
    public var dismissOnBackdropTap: Bool?
    public var transition: AGUITransition?
    public var animation: AGUIAnimation?

    public init(
        backdropDimming: Double? = nil,
        dismissOnBackdropTap: Bool? = nil,
        transition: AGUITransition? = nil,
        animation: AGUIAnimation? = nil
    ) {
        self.backdropDimming = backdropDimming
        self.dismissOnBackdropTap = dismissOnBackdropTap
        self.transition = transition
        self.animation = animation
    }
}

/// Snap height detent for an interactive bottom `drawer` container.
public enum AGUIDrawerDetent: Codable, Equatable, Hashable, Sendable {
    case small
    case medium
    case large
    case fraction(Double)

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let raw = try? container.decode(String.self) {
            switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "small", "collapsed", "peek":
                self = .small
            case "medium", "half":
                self = .medium
            case "large", "expanded", "full":
                self = .large
            default:
                if let parsed = Double(raw) {
                    self = .fraction(Self.clamp(parsed))
                } else {
                    throw DecodingError.dataCorruptedError(
                        in: container,
                        debugDescription: "Unsupported AGUIDrawerDetent '\(raw)'. Expected 'small', 'medium', 'large', or a fraction 0.15...0.95."
                    )
                }
            }
            return
        }
        let value = try container.decode(Double.self)
        self = .fraction(Self.clamp(value))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .small:
            try container.encode("small")
        case .medium:
            try container.encode("medium")
        case .large:
            try container.encode("large")
        case .fraction(let value):
            try container.encode(value)
        }
    }

    public var resolvedFraction: Double {
        switch self {
        case .small: return 0.27
        case .medium: return 0.50
        case .large: return 0.86
        case .fraction(let value): return Self.clamp(value)
        }
    }

    public var stateValue: AGUIValue {
        switch self {
        case .small: return .string("small")
        case .medium: return .string("medium")
        case .large: return .string("large")
        case .fraction(let value): return .double(value)
        }
    }

    public static func fromStateValue(_ value: AGUIValue?) -> AGUIDrawerDetent? {
        guard let value else { return nil }
        switch value {
        case .string(let raw):
            switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            case "small", "collapsed", "peek": return .small
            case "medium", "half": return .medium
            case "large", "expanded", "full": return .large
            default:
                if let parsed = Double(raw) { return .fraction(clamp(parsed)) }
                return nil
            }
        case .double(let d):
            return .fraction(clamp(d))
        case .int(let i):
            return .fraction(clamp(Double(i)))
        default:
            return nil
        }
    }

    private static func clamp(_ value: Double) -> Double {
        min(max(value, 0.15), 0.95)
    }
}
