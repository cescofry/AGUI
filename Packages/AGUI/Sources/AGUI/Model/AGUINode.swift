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

public enum AGUIToggleStyleToken: String, Codable, Equatable, Sendable {
    case automatic
    case `switch`
    case button
}

public enum AGUITextFieldStyleToken: String, Codable, Equatable, Sendable {
    case automatic
    case plain
    case roundedBorder
}

public enum AGUIKeyboardType: String, Codable, Equatable, Sendable {
    case `default`
    case email
    case number
    case decimal
    case url
    case phone
}

public enum AGUIAutocapitalization: String, Codable, Equatable, Sendable {
    case sentences
    case words
    case characters
    case never
}

public enum AGUISubmitLabel: String, Codable, Equatable, Sendable {
    case done
    case go
    case send
    case search
    case next
    case `continue`
    case `return`

    public var swiftUISubmitLabel: SubmitLabel {
        switch self {
        case .done: return .done
        case .go: return .go
        case .send: return .send
        case .search: return .search
        case .next: return .next
        case .continue: return .continue
        case .return: return .return
        }
    }
}

public enum AGUIPickerStyleToken: String, Codable, Equatable, Sendable {
    case automatic
    case menu
    case segmented
    case wheel
    case inline
}

/// An option presented by a `picker` view.
/// Decodes either a plain string (used for both `label` and `value`) or an object `{ "label", "value", "systemImage" }`.
public struct AGUIPickerOption: Codable, Equatable, Identifiable, Sendable {
    public var id: String { value }
    public var label: String
    public var value: String
    public var systemImage: String?

    public init(label: String, value: String? = nil, systemImage: String? = nil) {
        self.label = label
        self.value = value ?? label
        self.systemImage = systemImage
    }

    private enum CodingKeys: String, CodingKey {
        case label
        case value
        case systemImage
    }

    public init(from decoder: Decoder) throws {
        if let single = try? decoder.singleValueContainer(),
           let raw = try? single.decode(String.self) {
            self.init(label: raw, value: raw, systemImage: nil)
            return
        }

        let container = try decoder.container(keyedBy: CodingKeys.self)
        let decodedValue = try container.decodeIfPresent(String.self, forKey: .value)
        let decodedLabel = try container.decodeIfPresent(String.self, forKey: .label)
        guard let resolvedValue = decodedValue ?? decodedLabel else {
            throw DecodingError.keyNotFound(
                CodingKeys.value,
                DecodingError.Context(
                    codingPath: decoder.codingPath,
                    debugDescription: "AGUIPickerOption requires a 'value' or 'label'."
                )
            )
        }
        self.init(
            label: decodedLabel ?? resolvedValue,
            value: resolvedValue,
            systemImage: try container.decodeIfPresent(String.self, forKey: .systemImage)
        )
    }

    public func encode(to encoder: Encoder) throws {
        if label == value && systemImage == nil {
            var single = encoder.singleValueContainer()
            try single.encode(value)
        } else {
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode(label, forKey: .label)
            try container.encode(value, forKey: .value)
            try container.encodeIfPresent(systemImage, forKey: .systemImage)
        }
    }
}

public enum AGUIDatePickerComponent: String, Codable, Equatable, Hashable, Sendable {
    case date
    case hourAndMinute

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        switch raw {
        case "date":
            self = .date
        case "hourAndMinute", "time":
            self = .hourAndMinute
        default:
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported AGUIDatePickerComponent '\(raw)'. Expected 'date' or 'hourAndMinute'."
            )
        }
    }

    public static func swiftUIComponents(from list: [AGUIDatePickerComponent]?) -> DatePickerComponents {
        guard let list, !list.isEmpty else {
            return [.date, .hourAndMinute]
        }
        var result: DatePickerComponents = []
        for component in list {
            switch component {
            case .date:
                result.insert(.date)
            case .hourAndMinute:
                result.insert(.hourAndMinute)
            }
        }
        return result.isEmpty ? [.date, .hourAndMinute] : result
    }
}

public enum AGUIDatePickerStyleToken: String, Codable, Equatable, Sendable {
    case automatic
    case compact
    case graphical
    case wheel
}

public enum AGUIMapStyleToken: String, Codable, Equatable, Sendable {
    case standard
    case imagery
    case hybrid
}

public enum AGUIMapInteractionMode: String, Codable, Equatable, Hashable, Sendable {
    case pan
    case zoom
    case rotate
    case pitch
    case all
    case none
}

/// A pin/marker placed on a `map` view.
public struct AGUIMapMarker: Codable, Equatable, Sendable {
    public var id: String?
    public var title: String
    public var latitude: Double
    public var longitude: Double
    public var systemImage: String?
    public var tint: String?

    public var resolvedID: String {
        id ?? "\(title)@\(latitude),\(longitude)"
    }

    public init(
        id: String? = nil,
        title: String,
        latitude: Double,
        longitude: Double,
        systemImage: String? = nil,
        tint: String? = nil
    ) {
        self.id = id
        self.title = title
        self.latitude = latitude
        self.longitude = longitude
        self.systemImage = systemImage
        self.tint = tint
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
    case toggle(
        label: String,
        bind: String,
        systemImage: String?,
        toggleStyle: AGUIToggleStyleToken?,
        disabledWhen: String?
    )
    case textField(
        placeholder: String,
        label: String?,
        bind: String,
        secure: Bool?,
        keyboardType: AGUIKeyboardType?,
        autocapitalization: AGUIAutocapitalization?,
        autocorrectionDisabled: Bool?,
        textFieldStyle: AGUITextFieldStyleToken?,
        submitLabel: AGUISubmitLabel?,
        disabledWhen: String?
    )
    case textArea(
        placeholder: String?,
        bind: String,
        minHeight: Double?,
        autocorrectionDisabled: Bool?,
        disabledWhen: String?
    )
    case picker(
        label: String,
        options: [AGUIPickerOption],
        bind: String,
        pickerStyle: AGUIPickerStyleToken?,
        disabledWhen: String?
    )
    case datePicker(
        label: String,
        bind: String,
        displayedComponents: [AGUIDatePickerComponent]?,
        datePickerStyle: AGUIDatePickerStyleToken?,
        minDate: String?,
        maxDate: String?,
        disabledWhen: String?
    )
    case slider(
        bind: String,
        min: Double?,
        max: Double?,
        step: Double?,
        label: String?,
        disabledWhen: String?
    )
    case link(
        label: String,
        url: String?,
        artifactId: String?,
        systemImage: String?,
        disabledWhen: String?
    )
    case map(
        latitude: Double?,
        longitude: Double?,
        latitudeDelta: Double?,
        longitudeDelta: Double?,
        markers: [AGUIMapMarker]?,
        mapStyle: AGUIMapStyleToken?,
        interactionModes: [AGUIMapInteractionMode]?
    )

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

        // Button & shared interactive keys
        case label
        case systemImage
        case action
        case actions
        case role
        case disabledWhen

        // Input binding & control keys
        case bind
        case toggleStyle
        case placeholder
        case secure
        case keyboardType
        case autocapitalization
        case autocorrectionDisabled
        case textFieldStyle
        case submitLabel
        case minHeight
        case options
        case pickerStyle
        case displayedComponents
        case datePickerStyle
        case minDate
        case maxDate
        case min
        case max
        case step
        case url

        // Map keys
        case latitude
        case longitude
        case latitudeDelta
        case longitudeDelta
        case markers
        case mapStyle
        case interactionModes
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

        case "toggle":
            let label = try container.decodeIfPresent(String.self, forKey: .label) ?? ""
            let bind = try container.decode(String.self, forKey: .bind)
            let systemImage = try container.decodeIfPresent(String.self, forKey: .systemImage)
            let toggleStyle = try container.decodeIfPresent(AGUIToggleStyleToken.self, forKey: .toggleStyle)
            let disabledWhen = try container.decodeIfPresent(String.self, forKey: .disabledWhen)
            self.kind = .toggle(
                label: label,
                bind: bind,
                systemImage: systemImage,
                toggleStyle: toggleStyle,
                disabledWhen: disabledWhen
            )

        case "textField":
            let placeholder = try container.decodeIfPresent(String.self, forKey: .placeholder) ?? ""
            let label = try container.decodeIfPresent(String.self, forKey: .label)
            let bind = try container.decode(String.self, forKey: .bind)
            let secure = try container.decodeIfPresent(Bool.self, forKey: .secure)
            let keyboardType = try container.decodeIfPresent(AGUIKeyboardType.self, forKey: .keyboardType)
            let autocapitalization = try container.decodeIfPresent(AGUIAutocapitalization.self, forKey: .autocapitalization)
            let autocorrectionDisabled = try container.decodeIfPresent(Bool.self, forKey: .autocorrectionDisabled)
            let textFieldStyle = try container.decodeIfPresent(AGUITextFieldStyleToken.self, forKey: .textFieldStyle)
            let submitLabel = try container.decodeIfPresent(AGUISubmitLabel.self, forKey: .submitLabel)
            let disabledWhen = try container.decodeIfPresent(String.self, forKey: .disabledWhen)
            self.kind = .textField(
                placeholder: placeholder,
                label: label,
                bind: bind,
                secure: secure,
                keyboardType: keyboardType,
                autocapitalization: autocapitalization,
                autocorrectionDisabled: autocorrectionDisabled,
                textFieldStyle: textFieldStyle,
                submitLabel: submitLabel,
                disabledWhen: disabledWhen
            )

        case "textArea", "textarea":
            let placeholder = try container.decodeIfPresent(String.self, forKey: .placeholder)
            let bind = try container.decode(String.self, forKey: .bind)
            let minHeight = try container.decodeIfPresent(Double.self, forKey: .minHeight)
            let autocorrectionDisabled = try container.decodeIfPresent(Bool.self, forKey: .autocorrectionDisabled)
            let disabledWhen = try container.decodeIfPresent(String.self, forKey: .disabledWhen)
            self.kind = .textArea(
                placeholder: placeholder,
                bind: bind,
                minHeight: minHeight,
                autocorrectionDisabled: autocorrectionDisabled,
                disabledWhen: disabledWhen
            )

        case "picker":
            let label = try container.decodeIfPresent(String.self, forKey: .label) ?? ""
            let options = try container.decodeIfPresent([AGUIPickerOption].self, forKey: .options) ?? []
            let bind = try container.decode(String.self, forKey: .bind)
            let pickerStyle = try container.decodeIfPresent(AGUIPickerStyleToken.self, forKey: .pickerStyle)
            let disabledWhen = try container.decodeIfPresent(String.self, forKey: .disabledWhen)
            self.kind = .picker(
                label: label,
                options: options,
                bind: bind,
                pickerStyle: pickerStyle,
                disabledWhen: disabledWhen
            )

        case "datePicker":
            let label = try container.decodeIfPresent(String.self, forKey: .label) ?? ""
            let bind = try container.decode(String.self, forKey: .bind)
            let displayedComponents = try container.decodeIfPresent([AGUIDatePickerComponent].self, forKey: .displayedComponents)
            let datePickerStyle = try container.decodeIfPresent(AGUIDatePickerStyleToken.self, forKey: .datePickerStyle)
            let minDate = try container.decodeIfPresent(String.self, forKey: .minDate)
            let maxDate = try container.decodeIfPresent(String.self, forKey: .maxDate)
            let disabledWhen = try container.decodeIfPresent(String.self, forKey: .disabledWhen)
            self.kind = .datePicker(
                label: label,
                bind: bind,
                displayedComponents: displayedComponents,
                datePickerStyle: datePickerStyle,
                minDate: minDate,
                maxDate: maxDate,
                disabledWhen: disabledWhen
            )

        case "slider":
            let bind = try container.decode(String.self, forKey: .bind)
            let min = try container.decodeIfPresent(Double.self, forKey: .min)
            let max = try container.decodeIfPresent(Double.self, forKey: .max)
            let step = try container.decodeIfPresent(Double.self, forKey: .step)
            let label = try container.decodeIfPresent(String.self, forKey: .label)
            let disabledWhen = try container.decodeIfPresent(String.self, forKey: .disabledWhen)
            self.kind = .slider(
                bind: bind,
                min: min,
                max: max,
                step: step,
                label: label,
                disabledWhen: disabledWhen
            )

        case "link":
            let label = try container.decode(String.self, forKey: .label)
            let url = try container.decodeIfPresent(String.self, forKey: .url)
            let artifactId = try container.decodeIfPresent(String.self, forKey: .artifactId)
            let systemImage = try container.decodeIfPresent(String.self, forKey: .systemImage)
            let disabledWhen = try container.decodeIfPresent(String.self, forKey: .disabledWhen)
            self.kind = .link(
                label: label,
                url: url,
                artifactId: artifactId,
                systemImage: systemImage,
                disabledWhen: disabledWhen
            )

        case "map":
            let latitude = try container.decodeIfPresent(Double.self, forKey: .latitude)
            let longitude = try container.decodeIfPresent(Double.self, forKey: .longitude)
            let latitudeDelta = try container.decodeIfPresent(Double.self, forKey: .latitudeDelta)
            let longitudeDelta = try container.decodeIfPresent(Double.self, forKey: .longitudeDelta)
            let markers = try container.decodeIfPresent([AGUIMapMarker].self, forKey: .markers)
            let mapStyle = try container.decodeIfPresent(AGUIMapStyleToken.self, forKey: .mapStyle)
            let interactionModes = try container.decodeIfPresent([AGUIMapInteractionMode].self, forKey: .interactionModes)
            self.kind = .map(
                latitude: latitude,
                longitude: longitude,
                latitudeDelta: latitudeDelta,
                longitudeDelta: longitudeDelta,
                markers: markers,
                mapStyle: mapStyle,
                interactionModes: interactionModes
            )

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

        case .toggle(let label, let bind, let systemImage, let toggleStyle, let disabledWhen):
            try container.encode("toggle", forKey: .type)
            try container.encode(label, forKey: .label)
            try container.encode(bind, forKey: .bind)
            try container.encodeIfPresent(systemImage, forKey: .systemImage)
            try container.encodeIfPresent(toggleStyle, forKey: .toggleStyle)
            try container.encodeIfPresent(disabledWhen, forKey: .disabledWhen)

        case .textField(
            let placeholder,
            let label,
            let bind,
            let secure,
            let keyboardType,
            let autocapitalization,
            let autocorrectionDisabled,
            let textFieldStyle,
            let submitLabel,
            let disabledWhen
        ):
            try container.encode("textField", forKey: .type)
            try container.encode(placeholder, forKey: .placeholder)
            try container.encodeIfPresent(label, forKey: .label)
            try container.encode(bind, forKey: .bind)
            try container.encodeIfPresent(secure, forKey: .secure)
            try container.encodeIfPresent(keyboardType, forKey: .keyboardType)
            try container.encodeIfPresent(autocapitalization, forKey: .autocapitalization)
            try container.encodeIfPresent(autocorrectionDisabled, forKey: .autocorrectionDisabled)
            try container.encodeIfPresent(textFieldStyle, forKey: .textFieldStyle)
            try container.encodeIfPresent(submitLabel, forKey: .submitLabel)
            try container.encodeIfPresent(disabledWhen, forKey: .disabledWhen)

        case .textArea(let placeholder, let bind, let minHeight, let autocorrectionDisabled, let disabledWhen):
            try container.encode("textArea", forKey: .type)
            try container.encodeIfPresent(placeholder, forKey: .placeholder)
            try container.encode(bind, forKey: .bind)
            try container.encodeIfPresent(minHeight, forKey: .minHeight)
            try container.encodeIfPresent(autocorrectionDisabled, forKey: .autocorrectionDisabled)
            try container.encodeIfPresent(disabledWhen, forKey: .disabledWhen)

        case .picker(let label, let options, let bind, let pickerStyle, let disabledWhen):
            try container.encode("picker", forKey: .type)
            try container.encode(label, forKey: .label)
            try container.encode(options, forKey: .options)
            try container.encode(bind, forKey: .bind)
            try container.encodeIfPresent(pickerStyle, forKey: .pickerStyle)
            try container.encodeIfPresent(disabledWhen, forKey: .disabledWhen)

        case .datePicker(let label, let bind, let displayedComponents, let datePickerStyle, let minDate, let maxDate, let disabledWhen):
            try container.encode("datePicker", forKey: .type)
            try container.encode(label, forKey: .label)
            try container.encode(bind, forKey: .bind)
            try container.encodeIfPresent(displayedComponents, forKey: .displayedComponents)
            try container.encodeIfPresent(datePickerStyle, forKey: .datePickerStyle)
            try container.encodeIfPresent(minDate, forKey: .minDate)
            try container.encodeIfPresent(maxDate, forKey: .maxDate)
            try container.encodeIfPresent(disabledWhen, forKey: .disabledWhen)

        case .slider(let bind, let min, let max, let step, let label, let disabledWhen):
            try container.encode("slider", forKey: .type)
            try container.encode(bind, forKey: .bind)
            try container.encodeIfPresent(min, forKey: .min)
            try container.encodeIfPresent(max, forKey: .max)
            try container.encodeIfPresent(step, forKey: .step)
            try container.encodeIfPresent(label, forKey: .label)
            try container.encodeIfPresent(disabledWhen, forKey: .disabledWhen)

        case .link(let label, let url, let artifactId, let systemImage, let disabledWhen):
            try container.encode("link", forKey: .type)
            try container.encode(label, forKey: .label)
            try container.encodeIfPresent(url, forKey: .url)
            try container.encodeIfPresent(artifactId, forKey: .artifactId)
            try container.encodeIfPresent(systemImage, forKey: .systemImage)
            try container.encodeIfPresent(disabledWhen, forKey: .disabledWhen)

        case .map(let latitude, let longitude, let latitudeDelta, let longitudeDelta, let markers, let mapStyle, let interactionModes):
            try container.encode("map", forKey: .type)
            try container.encodeIfPresent(latitude, forKey: .latitude)
            try container.encodeIfPresent(longitude, forKey: .longitude)
            try container.encodeIfPresent(latitudeDelta, forKey: .latitudeDelta)
            try container.encodeIfPresent(longitudeDelta, forKey: .longitudeDelta)
            try container.encodeIfPresent(markers, forKey: .markers)
            try container.encodeIfPresent(mapStyle, forKey: .mapStyle)
            try container.encodeIfPresent(interactionModes, forKey: .interactionModes)

        case .unknown(let type):
            try container.encode(type, forKey: .type)
        }
    }
}
