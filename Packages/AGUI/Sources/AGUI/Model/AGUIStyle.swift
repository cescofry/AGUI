import Foundation
import SwiftUI

public enum AGUIFontToken: String, Codable, Equatable, Sendable {
    case largeTitle
    case title
    case title2
    case title3
    case headline
    case subheadline
    case body
    case callout
    case caption
    case caption2
    case footnote

    public var swiftUIFont: Font {
        switch self {
        case .largeTitle: return .largeTitle
        case .title: return .title
        case .title2: return .title2
        case .title3: return .title3
        case .headline: return .headline
        case .subheadline: return .subheadline
        case .body: return .body
        case .callout: return .callout
        case .caption: return .caption
        case .caption2: return .caption2
        case .footnote: return .footnote
        }
    }
}

public enum AGUIFontWeight: String, Codable, Equatable, Sendable {
    case ultraLight
    case thin
    case light
    case regular
    case medium
    case semibold
    case bold
    case heavy
    case black

    public var swiftUIWeight: Font.Weight {
        switch self {
        case .ultraLight: return .ultraLight
        case .thin: return .thin
        case .light: return .light
        case .regular: return .regular
        case .medium: return .medium
        case .semibold: return .semibold
        case .bold: return .bold
        case .heavy: return .heavy
        case .black: return .black
        }
    }
}

public enum AGUIAlignment: String, Codable, Equatable, Sendable {
    case center
    case leading
    case trailing
    case top
    case bottom
    case topLeading
    case topTrailing
    case bottomLeading
    case bottomTrailing

    public var swiftUIAlignment: Alignment {
        switch self {
        case .center: return .center
        case .leading: return .leading
        case .trailing: return .trailing
        case .top: return .top
        case .bottom: return .bottom
        case .topLeading: return .topLeading
        case .topTrailing: return .topTrailing
        case .bottomLeading: return .bottomLeading
        case .bottomTrailing: return .bottomTrailing
        }
    }

    public var horizontalAlignment: HorizontalAlignment {
        switch self {
        case .leading, .topLeading, .bottomLeading:
            return .leading
        case .trailing, .topTrailing, .bottomTrailing:
            return .trailing
        default:
            return .center
        }
    }

    public var verticalAlignment: VerticalAlignment {
        switch self {
        case .top, .topLeading, .topTrailing:
            return .top
        case .bottom, .bottomLeading, .bottomTrailing:
            return .bottom
        default:
            return .center
        }
    }

    public var textAlignment: TextAlignment {
        switch self {
        case .leading, .topLeading, .bottomLeading:
            return .leading
        case .trailing, .topTrailing, .bottomTrailing:
            return .trailing
        default:
            return .center
        }
    }
}

public enum AGUIButtonStyleToken: String, Codable, Equatable, Sendable {
    case automatic
    case bordered
    case borderedProminent
    case plain
}

public enum AGUIClipShapeToken: String, Codable, Equatable, Sendable {
    case circle
    case capsule
    case roundedRectangle
}

public struct AGUIShadow: Codable, Equatable, Sendable {
    public var color: String?
    public var radius: Double
    public var x: Double?
    public var y: Double?

    public init(color: String? = nil, radius: Double = 8, x: Double? = nil, y: Double? = nil) {
        self.color = color
        self.radius = radius
        self.x = x
        self.y = y
    }

    private enum CodingKeys: String, CodingKey {
        case color, radius, x, y
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.color = try container.decodeIfPresent(String.self, forKey: .color)
        self.radius = try container.decodeIfPresent(Double.self, forKey: .radius) ?? 8
        self.x = try container.decodeIfPresent(Double.self, forKey: .x)
        self.y = try container.decodeIfPresent(Double.self, forKey: .y)
    }
}

public enum AGUISafeAreaEdge: String, Codable, Equatable, Hashable, Sendable {
    case all
    case top
    case bottom
    case leading
    case trailing
    case horizontal
    case vertical

    public var swiftUIEdges: Edge.Set {
        switch self {
        case .all: return .all
        case .top: return .top
        case .bottom: return .bottom
        case .leading: return .leading
        case .trailing: return .trailing
        case .horizontal: return .horizontal
        case .vertical: return .vertical
        }
    }
}

/// Decodes either a boolean (`true` -> `.all`), a single edge string (`"top"`), or an array of edges (`["top", "bottom"]`).
public struct AGUIIgnoresSafeArea: Codable, Equatable, Sendable {
    public var edges: [AGUISafeAreaEdge]

    public init(edges: [AGUISafeAreaEdge]) {
        self.edges = edges
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let flag = try? container.decode(Bool.self) {
            self.edges = flag ? [.all] : []
        } else if let single = try? container.decode(AGUISafeAreaEdge.self) {
            self.edges = [single]
        } else {
            self.edges = try container.decode([AGUISafeAreaEdge].self)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        if edges.isEmpty {
            try container.encode(false)
        } else if edges == [.all] {
            try container.encode(true)
        } else if edges.count == 1, let only = edges.first {
            try container.encode(only)
        } else {
            try container.encode(edges)
        }
    }

    public var swiftUIEdgeSet: Edge.Set {
        var result: Edge.Set = []
        for edge in edges {
            result.formUnion(edge.swiftUIEdges)
        }
        return result
    }
}

/// Conditional style overlay merged onto a node's resolved style when `condition` evaluates truthy.
public struct AGUIConditionalStyle: Codable, Equatable, Sendable {
    public var condition: String
    public var style: String?
    public var styles: [String]?
    public var inlineStyle: AGUIStyle?

    public init(
        condition: String,
        style: String? = nil,
        styles: [String]? = nil,
        inlineStyle: AGUIStyle? = nil
    ) {
        self.condition = condition
        self.style = style
        self.styles = styles
        self.inlineStyle = inlineStyle
    }
}

public struct AGUIPadding: Codable, Equatable, Sendable {
    public var top: Double?
    public var leading: Double?
    public var bottom: Double?
    public var trailing: Double?

    public init(top: Double? = nil, leading: Double? = nil, bottom: Double? = nil, trailing: Double? = nil) {
        self.top = top
        self.leading = leading
        self.bottom = bottom
        self.trailing = trailing
    }

    public init(all value: Double) {
        self.top = value
        self.leading = value
        self.bottom = value
        self.trailing = value
    }

    private enum CodingKeys: String, CodingKey {
        case top, leading, bottom, trailing
    }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let uniform = try? single.decode(Double.self) {
            self.init(all: uniform)
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            top: try container.decodeIfPresent(Double.self, forKey: .top),
            leading: try container.decodeIfPresent(Double.self, forKey: .leading),
            bottom: try container.decodeIfPresent(Double.self, forKey: .bottom),
            trailing: try container.decodeIfPresent(Double.self, forKey: .trailing)
        )
    }

    public func encode(to encoder: Encoder) throws {
        if let top, top == leading, top == bottom, top == trailing {
            var single = encoder.singleValueContainer()
            try single.encode(top)
        } else {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encodeIfPresent(top, forKey: .top)
            try container.encodeIfPresent(leading, forKey: .leading)
            try container.encodeIfPresent(bottom, forKey: .bottom)
            try container.encodeIfPresent(trailing, forKey: .trailing)
        }
    }

    public var edgeInsets: EdgeInsets {
        EdgeInsets(
            top: CGFloat(top ?? 0),
            leading: CGFloat(leading ?? 0),
            bottom: CGFloat(bottom ?? 0),
            trailing: CGFloat(trailing ?? 0)
        )
    }
}

public enum AGUIDimension: Codable, Equatable, Sendable {
    case fixed(Double)
    case infinity

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let string = try? container.decode(String.self) {
            if string.lowercased() == "infinity" {
                self = .infinity
                return
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported AGUIDimension string '\(string)'. Expected 'infinity' or a number."
            )
        }
        let value = try container.decode(Double.self)
        self = .fixed(value)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .fixed(let value):
            try container.encode(value)
        case .infinity:
            try container.encode("infinity")
        }
    }

    public var cgFloatValue: CGFloat {
        switch self {
        case .fixed(let value):
            return CGFloat(value)
        case .infinity:
            return .infinity
        }
    }
}

/// Reusable semantic style definition that resolves into SwiftUI modifiers.
public struct AGUIStyle: Codable, Equatable, Sendable {
    public var font: AGUIFontToken?
    public var fontSize: Double?
    public var fontWeight: AGUIFontWeight?
    public var foregroundColor: String?
    public var backgroundColor: String?
    public var padding: AGUIPadding?
    public var cornerRadius: Double?
    public var clipShape: AGUIClipShapeToken?
    public var borderColor: String?
    public var borderWidth: Double?
    public var shadow: AGUIShadow?
    public var width: Double?
    public var height: Double?
    public var maxWidth: AGUIDimension?
    public var maxHeight: AGUIDimension?
    public var frameAlignment: AGUIAlignment?
    public var opacity: Double?
    public var buttonStyle: AGUIButtonStyleToken?
    public var ignoresSafeArea: AGUIIgnoresSafeArea?

    public init(
        font: AGUIFontToken? = nil,
        fontSize: Double? = nil,
        fontWeight: AGUIFontWeight? = nil,
        foregroundColor: String? = nil,
        backgroundColor: String? = nil,
        padding: AGUIPadding? = nil,
        cornerRadius: Double? = nil,
        clipShape: AGUIClipShapeToken? = nil,
        borderColor: String? = nil,
        borderWidth: Double? = nil,
        shadow: AGUIShadow? = nil,
        width: Double? = nil,
        height: Double? = nil,
        maxWidth: AGUIDimension? = nil,
        maxHeight: AGUIDimension? = nil,
        frameAlignment: AGUIAlignment? = nil,
        opacity: Double? = nil,
        buttonStyle: AGUIButtonStyleToken? = nil,
        ignoresSafeArea: AGUIIgnoresSafeArea? = nil
    ) {
        self.font = font
        self.fontSize = fontSize
        self.fontWeight = fontWeight
        self.foregroundColor = foregroundColor
        self.backgroundColor = backgroundColor
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.clipShape = clipShape
        self.borderColor = borderColor
        self.borderWidth = borderWidth
        self.shadow = shadow
        self.width = width
        self.height = height
        self.maxWidth = maxWidth
        self.maxHeight = maxHeight
        self.frameAlignment = frameAlignment
        self.opacity = opacity
        self.buttonStyle = buttonStyle
        self.ignoresSafeArea = ignoresSafeArea
    }

    /// Merges another style on top of `self`, overriding any non-nil properties.
    public func merged(with override: AGUIStyle) -> AGUIStyle {
        AGUIStyle(
            font: override.font ?? font,
            fontSize: override.fontSize ?? fontSize,
            fontWeight: override.fontWeight ?? fontWeight,
            foregroundColor: override.foregroundColor ?? foregroundColor,
            backgroundColor: override.backgroundColor ?? backgroundColor,
            padding: override.padding ?? padding,
            cornerRadius: override.cornerRadius ?? cornerRadius,
            clipShape: override.clipShape ?? clipShape,
            borderColor: override.borderColor ?? borderColor,
            borderWidth: override.borderWidth ?? borderWidth,
            shadow: override.shadow ?? shadow,
            width: override.width ?? width,
            height: override.height ?? height,
            maxWidth: override.maxWidth ?? maxWidth,
            maxHeight: override.maxHeight ?? maxHeight,
            frameAlignment: override.frameAlignment ?? frameAlignment,
            opacity: override.opacity ?? opacity,
            buttonStyle: override.buttonStyle ?? buttonStyle,
            ignoresSafeArea: override.ignoresSafeArea ?? ignoresSafeArea
        )
    }
}

public enum AGUIColorParser {
    public struct RGBA: Equatable, Sendable {
        public let red: Double
        public let green: Double
        public let blue: Double
        public let alpha: Double
    }

    public static func parseHex(_ raw: String) -> RGBA? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("#") else { return nil }
        let hex = String(trimmed.dropFirst())
        guard hex.count == 3 || hex.count == 6 || hex.count == 8, let value = UInt64(hex, radix: 16) else {
            return nil
        }
        if hex.count == 3 {
            let r = Double((value & 0xF00) >> 8) / 15.0
            let g = Double((value & 0x0F0) >> 4) / 15.0
            let b = Double(value & 0x00F) / 15.0
            return RGBA(red: r, green: g, blue: b, alpha: 1.0)
        } else if hex.count == 6 {
            let r = Double((value & 0xFF0000) >> 16) / 255.0
            let g = Double((value & 0x00FF00) >> 8) / 255.0
            let b = Double(value & 0x0000FF) / 255.0
            return RGBA(red: r, green: g, blue: b, alpha: 1.0)
        } else {
            let r = Double((value & 0xFF000000) >> 24) / 255.0
            let g = Double((value & 0x00FF0000) >> 16) / 255.0
            let b = Double((value & 0x0000FF00) >> 8) / 255.0
            let a = Double(value & 0x000000FF) / 255.0
            return RGBA(red: r, green: g, blue: b, alpha: a)
        }
    }

    public static func color(from token: String) -> Color? {
        if let rgba = parseHex(token) {
            return Color(.sRGB, red: rgba.red, green: rgba.green, blue: rgba.blue, opacity: rgba.alpha)
        }
        switch token.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "primary": return .primary
        case "secondary": return .secondary
        case "tertiary": return Color.primary.opacity(0.45)
        case "accent": return .accentColor
        case "red": return .red
        case "orange": return .orange
        case "yellow": return .yellow
        case "green": return .green
        case "mint": return .mint
        case "teal": return .teal
        case "cyan": return .cyan
        case "blue": return .blue
        case "indigo": return .indigo
        case "purple": return .purple
        case "pink": return .pink
        case "brown": return .brown
        case "gray", "grey": return .gray
        case "white": return .white
        case "black": return .black
        case "clear": return .clear
        case "systembackground":
            #if canImport(UIKit)
            return Color(uiColor: .systemBackground)
            #elseif canImport(AppKit)
            return Color(nsColor: .windowBackgroundColor)
            #else
            return .white
            #endif
        case "secondarysystembackground":
            #if canImport(UIKit)
            return Color(uiColor: .secondarySystemBackground)
            #elseif canImport(AppKit)
            return Color(nsColor: .controlBackgroundColor)
            #else
            return Color.gray.opacity(0.15)
            #endif
        case "tertiarysystembackground":
            #if canImport(UIKit)
            return Color(uiColor: .tertiarySystemBackground)
            #elseif canImport(AppKit)
            return Color(nsColor: .underPageBackgroundColor)
            #else
            return Color.gray.opacity(0.08)
            #endif
        default:
            return nil
        }
    }
}
