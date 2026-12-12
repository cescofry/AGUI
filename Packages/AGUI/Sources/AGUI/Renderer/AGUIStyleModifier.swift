import SwiftUI

/// Applies a resolved `AGUIStyle` to any SwiftUI view.
public struct AGUIStyleModifier: ViewModifier {
    public let style: AGUIStyle

    public init(style: AGUIStyle) {
        self.style = style
    }

    public func body(content: Content) -> some View {
        content
            .modifier(FontStyleModifier(style: style))
            .modifier(ForegroundModifier(colorToken: style.foregroundColor))
            .modifier(PaddingModifier(padding: style.padding))
            .modifier(FixedFrameModifier(style: style))
            .modifier(FlexibleFrameModifier(style: style))
            .modifier(BackgroundModifier(style: style))
            .modifier(ClipShapeModifier(style: style))
            .modifier(BorderModifier(style: style))
            .modifier(ShadowModifier(shadow: style.shadow))
            .modifier(OpacityModifier(opacity: style.opacity))
            .modifier(IgnoresSafeAreaModifier(ignoresSafeArea: style.ignoresSafeArea))
    }
}

private struct FontStyleModifier: ViewModifier {
    let style: AGUIStyle

    @ViewBuilder
    func body(content: Content) -> some View {
        if let size = style.fontSize {
            content.font(.system(size: CGFloat(size), weight: style.fontWeight?.swiftUIWeight ?? .regular))
        } else if let token = style.font {
            if let weight = style.fontWeight {
                content.font(token.swiftUIFont.weight(weight.swiftUIWeight))
            } else {
                content.font(token.swiftUIFont)
            }
        } else if let weight = style.fontWeight {
            content.fontWeight(weight.swiftUIWeight)
        } else {
            content
        }
    }
}

private struct ForegroundModifier: ViewModifier {
    let colorToken: String?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let token = colorToken, let color = AGUIColorParser.color(from: token) {
            content.foregroundStyle(color)
        } else {
            content
        }
    }
}

private struct PaddingModifier: ViewModifier {
    let padding: AGUIPadding?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let padding {
            content.padding(padding.edgeInsets)
        } else {
            content
        }
    }
}

private struct FixedFrameModifier: ViewModifier {
    let style: AGUIStyle

    @ViewBuilder
    func body(content: Content) -> some View {
        if style.width != nil || style.height != nil {
            content.frame(
                width: style.width.map { CGFloat($0) },
                height: style.height.map { CGFloat($0) },
                alignment: style.frameAlignment?.swiftUIAlignment ?? .center
            )
        } else {
            content
        }
    }
}

private struct FlexibleFrameModifier: ViewModifier {
    let style: AGUIStyle

    @ViewBuilder
    func body(content: Content) -> some View {
        if style.maxWidth != nil || style.maxHeight != nil {
            content.frame(
                maxWidth: style.maxWidth?.cgFloatValue,
                maxHeight: style.maxHeight?.cgFloatValue,
                alignment: style.frameAlignment?.swiftUIAlignment ?? .center
            )
        } else {
            content
        }
    }
}

private struct BackgroundModifier: ViewModifier {
    let style: AGUIStyle

    @ViewBuilder
    func body(content: Content) -> some View {
        if let token = style.backgroundColor, let color = AGUIColorParser.color(from: token) {
            switch style.clipShape {
            case .circle:
                content.background(color, in: Circle())
            case .capsule:
                content.background(color, in: Capsule())
            case .roundedRectangle:
                content.background(color, in: RoundedRectangle(cornerRadius: CGFloat(style.cornerRadius ?? 0)))
            case .none:
                if let radius = style.cornerRadius {
                    content.background(color, in: RoundedRectangle(cornerRadius: CGFloat(radius)))
                } else {
                    content.background(color)
                }
            }
        } else {
            content
        }
    }
}

private struct ClipShapeModifier: ViewModifier {
    let style: AGUIStyle

    @ViewBuilder
    func body(content: Content) -> some View {
        switch style.clipShape {
        case .circle:
            content.clipShape(Circle())
        case .capsule:
            content.clipShape(Capsule())
        case .roundedRectangle:
            content.clipShape(RoundedRectangle(cornerRadius: CGFloat(style.cornerRadius ?? 0)))
        case .none:
            if let radius = style.cornerRadius {
                content.clipShape(RoundedRectangle(cornerRadius: CGFloat(radius)))
            } else {
                content
            }
        }
    }
}

private struct BorderModifier: ViewModifier {
    let style: AGUIStyle

    @ViewBuilder
    func body(content: Content) -> some View {
        if let token = style.borderColor, let color = AGUIColorParser.color(from: token) {
            let lineWidth = CGFloat(style.borderWidth ?? 1)
            switch style.clipShape {
            case .circle:
                content.overlay(Circle().strokeBorder(color, lineWidth: lineWidth))
            case .capsule:
                content.overlay(Capsule().strokeBorder(color, lineWidth: lineWidth))
            case .roundedRectangle, .none:
                content.overlay(
                    RoundedRectangle(cornerRadius: CGFloat(style.cornerRadius ?? 0))
                        .strokeBorder(color, lineWidth: lineWidth)
                )
            }
        } else {
            content
        }
    }
}

private struct ShadowModifier: ViewModifier {
    let shadow: AGUIShadow?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let shadow {
            let color = shadow.color.flatMap { AGUIColorParser.color(from: $0) } ?? Color.black.opacity(0.14)
            content.shadow(
                color: color,
                radius: CGFloat(max(shadow.radius, 0)),
                x: CGFloat(shadow.x ?? 0),
                y: CGFloat(shadow.y ?? 0)
            )
        } else {
            content
        }
    }
}

private struct OpacityModifier: ViewModifier {
    let opacity: Double?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let opacity {
            content.opacity(opacity)
        } else {
            content
        }
    }
}

private struct IgnoresSafeAreaModifier: ViewModifier {
    let ignoresSafeArea: AGUIIgnoresSafeArea?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let ignoresSafeArea, !ignoresSafeArea.edges.isEmpty {
            content.ignoresSafeArea(.all, edges: ignoresSafeArea.swiftUIEdgeSet)
        } else {
            content
        }
    }
}

public extension View {
    func aguiStyle(_ style: AGUIStyle) -> some View {
        modifier(AGUIStyleModifier(style: style))
    }

    @ViewBuilder
    func aguiButtonStyle(_ token: AGUIButtonStyleToken?) -> some View {
        switch token {
        case .bordered:
            buttonStyle(.bordered)
        case .borderedProminent:
            buttonStyle(.borderedProminent)
        case .plain:
            buttonStyle(.plain)
        case .automatic, .none:
            buttonStyle(.automatic)
        }
    }
}
