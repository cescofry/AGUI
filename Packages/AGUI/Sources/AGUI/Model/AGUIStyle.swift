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
    public var borderColor: String?
    public var borderWidth: Double?
    public var width: Double?
    public var height: Double?
    public var maxWidth: AGUIDimension?
    public var maxHeight: AGUIDimension?
    public var frameAlignment: AGUIAlignment?
    public var opacity: Double?
    public var buttonStyle: AGUIButtonStyleToken?

    public init(
        font: AGUIFontToken? = nil,
        fontSize: Double? = nil,
        fontWeight: AGUIFontWeight? = nil,
        foregroundColor: String? = nil,
        backgroundColor: String? = nil,
        padding: AGUIPadding? = nil,
        cornerRadius: Double? = nil,
        borderColor: String? = nil,
        borderWidth: Double? = nil,
        width: Double? = nil,
        height: Double? = nil,
        maxWidth: AGUIDimension? = nil,
        maxHeight: AGUIDimension? = nil,
        frameAlignment: AGUIAlignment? = nil,
        opacity: Double? = nil,
        buttonStyle: AGUIButtonStyleToken? = nil
    ) {
        self.font = font
        self.fontSize = fontSize
        self.fontWeight = fontWeight
        self.foregroundColor = foregroundColor
        self.backgroundColor = backgroundColor
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.borderColor = borderColor
        self.borderWidth = borderWidth
        self.width = width
        self.height = height
        self.maxWidth = maxWidth
        self.maxHeight = maxHeight
        self.frameAlignment = frameAlignment
        self.opacity = opacity
        self.buttonStyle = buttonStyle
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
            borderColor: override.borderColor ?? borderColor,
            borderWidth: override.borderWidth ?? borderWidth,
            width: override.width ?? width,
            height: override.height ?? height,
            maxWidth: override.maxWidth ?? maxWidth,
            maxHeight: override.maxHeight ?? maxHeight,
            frameAlignment: override.frameAlignment ?? frameAlignment,
            opacity: override.opacity ?? opacity,
            buttonStyle: override.buttonStyle ?? buttonStyle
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
