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

public indirect enum AGUINodeKind: Equatable, Sendable {
    // Containers
    case vstack(spacing: Double?, alignment: AGUIAlignment?, children: [AGUINode])
    case hstack(spacing: Double?, alignment: AGUIAlignment?, children: [AGUINode])
    case zstack(alignment: AGUIAlignment?, children: [AGUINode])
    case scroll(axis: AGUIScrollAxis?, showsIndicators: Bool?, children: [AGUINode])
    case spacer(minLength: Double?)

    // Views
    case text(text: String, lineLimit: Int?, multilineAlignment: AGUIAlignment?)
    case image(
        artifactId: String?,
        systemName: String?,
        contentMode: AGUIContentMode?,
        renderingMode: AGUIImageRenderingMode?
    )
    case button(
        label: String,
        systemImage: String?,
        actions: [AGUIAction],
        role: AGUIButtonRole?,
        disabledWhen: String?
    )
    case divider

    // Forward-compatibility fallback
    case unknown(type: String)
}

/// A node in the recursive AGUI view hierarchy.
public struct AGUINode: Codable, Equatable, Sendable {
    public var id: String?
    public var kind: AGUINodeKind
    public var style: String?
    public var styles: [String]?
    public var inlineStyle: AGUIStyle?
    public var visibleWhen: String?

    public init(
        id: String? = nil,
        kind: AGUINodeKind,
        style: String? = nil,
        styles: [String]? = nil,
        inlineStyle: AGUIStyle? = nil,
        visibleWhen: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.style = style
        self.styles = styles
        self.inlineStyle = inlineStyle
        self.visibleWhen = visibleWhen
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case type
        case style
        case styles
        case inlineStyle
        case visibleWhen

        // Container keys
        case spacing
        case alignment
        case children
        case axis
        case showsIndicators
        case minLength

        // Text keys
        case text
        case lineLimit
        case multilineAlignment

        // Image keys
        case artifactId
        case systemName
        case contentMode
        case renderingMode

        // Button keys
        case label
        case systemImage
        case action
        case actions
        case role
        case disabledWhen
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id)
        self.style = try container.decodeIfPresent(String.self, forKey: .style)
        self.styles = try container.decodeIfPresent([String].self, forKey: .styles)
        self.inlineStyle = try container.decodeIfPresent(AGUIStyle.self, forKey: .inlineStyle)
        self.visibleWhen = try container.decodeIfPresent(String.self, forKey: .visibleWhen)

        let rawType = try container.decode(String.self, forKey: .type)
        switch rawType {
        case "vstack":
            let spacing = try container.decodeIfPresent(Double.self, forKey: .spacing)
            let alignment = try container.decodeIfPresent(AGUIAlignment.self, forKey: .alignment)
            let children = try container.decodeIfPresent([AGUINode].self, forKey: .children) ?? []
            self.kind = .vstack(spacing: spacing, alignment: alignment, children: children)

        case "hstack":
            let spacing = try container.decodeIfPresent(Double.self, forKey: .spacing)
            let alignment = try container.decodeIfPresent(AGUIAlignment.self, forKey: .alignment)
            let children = try container.decodeIfPresent([AGUINode].self, forKey: .children) ?? []
            self.kind = .hstack(spacing: spacing, alignment: alignment, children: children)

        case "zstack":
            let alignment = try container.decodeIfPresent(AGUIAlignment.self, forKey: .alignment)
            let children = try container.decodeIfPresent([AGUINode].self, forKey: .children) ?? []
            self.kind = .zstack(alignment: alignment, children: children)

        case "scroll":
            let axis = try container.decodeIfPresent(AGUIScrollAxis.self, forKey: .axis)
            let showsIndicators = try container.decodeIfPresent(Bool.self, forKey: .showsIndicators)
            let children = try container.decodeIfPresent([AGUINode].self, forKey: .children) ?? []
            self.kind = .scroll(axis: axis, showsIndicators: showsIndicators, children: children)

        case "spacer":
            let minLength = try container.decodeIfPresent(Double.self, forKey: .minLength)
            self.kind = .spacer(minLength: minLength)

        case "text":
            let text = try container.decode(String.self, forKey: .text)
            let lineLimit = try container.decodeIfPresent(Int.self, forKey: .lineLimit)
            let multilineAlignment = try container.decodeIfPresent(AGUIAlignment.self, forKey: .multilineAlignment)
            self.kind = .text(text: text, lineLimit: lineLimit, multilineAlignment: multilineAlignment)

        case "image":
            let artifactId = try container.decodeIfPresent(String.self, forKey: .artifactId)
            let systemName = try container.decodeIfPresent(String.self, forKey: .systemName)
            let contentMode = try container.decodeIfPresent(AGUIContentMode.self, forKey: .contentMode)
            let renderingMode = try container.decodeIfPresent(AGUIImageRenderingMode.self, forKey: .renderingMode)
            self.kind = .image(
                artifactId: artifactId,
                systemName: systemName,
                contentMode: contentMode,
                renderingMode: renderingMode
            )

        case "button":
            let label = try container.decode(String.self, forKey: .label)
            let systemImage = try container.decodeIfPresent(String.self, forKey: .systemImage)
            let singleAction = try container.decodeIfPresent(AGUIAction.self, forKey: .action)
            let multipleActions = try container.decodeIfPresent([AGUIAction].self, forKey: .actions) ?? []
            var resolvedActions: [AGUIAction] = []
            if let singleAction {
                resolvedActions.append(singleAction)
            }
            resolvedActions.append(contentsOf: multipleActions)
            let role = try container.decodeIfPresent(AGUIButtonRole.self, forKey: .role)
            let disabledWhen = try container.decodeIfPresent(String.self, forKey: .disabledWhen)
            self.kind = .button(
                label: label,
                systemImage: systemImage,
                actions: resolvedActions,
                role: role,
                disabledWhen: disabledWhen
            )

        case "divider":
            self.kind = .divider

        default:
            self.kind = .unknown(type: rawType)
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(id, forKey: .id)
        try container.encodeIfPresent(style, forKey: .style)
        try container.encodeIfPresent(styles, forKey: .styles)
        try container.encodeIfPresent(inlineStyle, forKey: .inlineStyle)
        try container.encodeIfPresent(visibleWhen, forKey: .visibleWhen)

        switch kind {
        case .vstack(let spacing, let alignment, let children):
            try container.encode("vstack", forKey: .type)
            try container.encodeIfPresent(spacing, forKey: .spacing)
            try container.encodeIfPresent(alignment, forKey: .alignment)
            try container.encode(children, forKey: .children)

        case .hstack(let spacing, let alignment, let children):
            try container.encode("hstack", forKey: .type)
            try container.encodeIfPresent(spacing, forKey: .spacing)
            try container.encodeIfPresent(alignment, forKey: .alignment)
            try container.encode(children, forKey: .children)

        case .zstack(let alignment, let children):
            try container.encode("zstack", forKey: .type)
            try container.encodeIfPresent(alignment, forKey: .alignment)
            try container.encode(children, forKey: .children)

        case .scroll(let axis, let showsIndicators, let children):
            try container.encode("scroll", forKey: .type)
            try container.encodeIfPresent(axis, forKey: .axis)
            try container.encodeIfPresent(showsIndicators, forKey: .showsIndicators)
            try container.encode(children, forKey: .children)

        case .spacer(let minLength):
            try container.encode("spacer", forKey: .type)
            try container.encodeIfPresent(minLength, forKey: .minLength)

        case .text(let text, let lineLimit, let multilineAlignment):
            try container.encode("text", forKey: .type)
            try container.encode(text, forKey: .text)
            try container.encodeIfPresent(lineLimit, forKey: .lineLimit)
            try container.encodeIfPresent(multilineAlignment, forKey: .multilineAlignment)

        case .image(let artifactId, let systemName, let contentMode, let renderingMode):
            try container.encode("image", forKey: .type)
            try container.encodeIfPresent(artifactId, forKey: .artifactId)
            try container.encodeIfPresent(systemName, forKey: .systemName)
            try container.encodeIfPresent(contentMode, forKey: .contentMode)
            try container.encodeIfPresent(renderingMode, forKey: .renderingMode)

        case .button(let label, let systemImage, let actions, let role, let disabledWhen):
            try container.encode("button", forKey: .type)
            try container.encode(label, forKey: .label)
            try container.encodeIfPresent(systemImage, forKey: .systemImage)
            if actions.count == 1, let first = actions.first {
                try container.encode(first, forKey: .action)
            } else if !actions.isEmpty {
                try container.encode(actions, forKey: .actions)
            }
            try container.encodeIfPresent(role, forKey: .role)
            try container.encodeIfPresent(disabledWhen, forKey: .disabledWhen)

        case .divider:
            try container.encode("divider", forKey: .type)

        case .unknown(let type):
            try container.encode(type, forKey: .type)
        }
    }
}
