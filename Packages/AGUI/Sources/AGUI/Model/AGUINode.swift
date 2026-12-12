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

    /// Converts a dynamic state array of strings or `{ label, value, systemImage }` objects into picker options.
    public static func fromStateValues(_ values: [AGUIValue]) -> [AGUIPickerOption] {
        values.compactMap { item -> AGUIPickerOption? in
            switch item {
            case .string(let text):
                return AGUIPickerOption(label: text, value: text)
            case .int(let number):
                let str = String(number)
                return AGUIPickerOption(label: str, value: str)
            case .double:
                let str = item.displayString
                return AGUIPickerOption(label: str, value: str)
            case .object(let dict):
                let valueStr = dict["value"]?.stringValue ?? dict["value"]?.displayString
                let labelStr = dict["label"]?.stringValue ?? dict["label"]?.displayString
                guard let resolvedValue = valueStr ?? labelStr else { return nil }
                return AGUIPickerOption(
                    label: labelStr ?? resolvedValue,
                    value: resolvedValue,
                    systemImage: dict["systemImage"]?.stringValue
                )
            case .bool, .null, .array:
                return nil
            }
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

public enum AGUIProgressStyleToken: String, Codable, Equatable, Sendable {
    case automatic
    case linear
    case circular
}

public enum AGUIMapInteractionMode: String, Codable, Equatable, Hashable, Sendable {
    case pan
    case zoom
    case rotate
    case pitch
    case all
    case none
}

public enum AGUIMapMarkerStyle: String, Codable, Equatable, Sendable {
    case marker
    case pin
    case pill
    case icon
}

public enum AGUIMapCameraMode: String, Codable, Equatable, Sendable {
    case manual
    case region
    case fitMarkers
    case followUser
}

public struct AGUIMapCoordinate: Codable, Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double

    public init(latitude: Double, longitude: Double) {
        self.latitude = latitude
        self.longitude = longitude
    }
}

public struct AGUIMapPolyline: Codable, Equatable, Sendable {
    public var id: String?
    public var coordinates: [AGUIMapCoordinate]
    public var color: String?
    public var lineWidth: Double?
    public var dashed: Bool?

    public var resolvedID: String {
        id ?? "polyline-\(coordinates.count)-\(coordinates.first?.latitude ?? 0)-\(coordinates.last?.longitude ?? 0)"
    }

    public init(
        id: String? = nil,
        coordinates: [AGUIMapCoordinate],
        color: String? = nil,
        lineWidth: Double? = nil,
        dashed: Bool? = nil
    ) {
        self.id = id
        self.coordinates = coordinates
        self.color = color
        self.lineWidth = lineWidth
        self.dashed = dashed
    }

    public static func fromStateValues(_ values: [AGUIValue]) -> [AGUIMapPolyline] {
        values.compactMap { entry -> AGUIMapPolyline? in
            guard case .object(let dict) = entry,
                  let rawCoords = dict["coordinates"]?.arrayValue else {
                return nil
            }
            let coords: [AGUIMapCoordinate] = rawCoords.compactMap { item in
                guard case .object(let c) = item,
                      let lat = c["latitude"]?.doubleValue ?? c["lat"]?.doubleValue,
                      let lon = c["longitude"]?.doubleValue ?? c["lng"]?.doubleValue ?? c["lon"]?.doubleValue else {
                    return nil
                }
                return AGUIMapCoordinate(latitude: lat, longitude: lon)
            }
            guard coords.count >= 2 else { return nil }
            return AGUIMapPolyline(
                id: dict["id"]?.stringValue,
                coordinates: coords,
                color: dict["color"]?.stringValue,
                lineWidth: dict["lineWidth"]?.doubleValue,
                dashed: dict["dashed"]?.boolValue
            )
        }
    }
}

/// A pin/marker placed on a `map` view.
public struct AGUIMapMarker: Codable, Equatable, Sendable {
    public var id: String?
    public var title: String
    public var subtitle: String?
    public var latitude: Double
    public var longitude: Double
    public var systemImage: String?
    public var tint: String?
    public var heading: Double?
    public var style: AGUIMapMarkerStyle?

    public var resolvedID: String {
        id ?? "\(title)@\(latitude),\(longitude)"
    }

    public init(
        id: String? = nil,
        title: String,
        subtitle: String? = nil,
        latitude: Double,
        longitude: Double,
        systemImage: String? = nil,
        tint: String? = nil,
        heading: Double? = nil,
        style: AGUIMapMarkerStyle? = nil
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.latitude = latitude
        self.longitude = longitude
        self.systemImage = systemImage
        self.tint = tint
        self.heading = heading
        self.style = style
    }

    public static func fromStateValues(_ values: [AGUIValue]) -> [AGUIMapMarker] {
        values.compactMap { entry -> AGUIMapMarker? in
            guard case .object(let dict) = entry,
                  let lat = dict["latitude"]?.doubleValue ?? dict["lat"]?.doubleValue,
                  let lon = dict["longitude"]?.doubleValue ?? dict["lng"]?.doubleValue ?? dict["lon"]?.doubleValue else {
                return nil
            }
            let title = dict["title"]?.displayString ?? ""
            let style = dict["style"]?.stringValue.flatMap(AGUIMapMarkerStyle.init(rawValue:))
            return AGUIMapMarker(
                id: dict["id"]?.stringValue,
                title: title,
                subtitle: dict["subtitle"]?.stringValue,
                latitude: lat,
                longitude: lon,
                systemImage: dict["systemImage"]?.stringValue,
                tint: dict["tint"]?.stringValue,
                heading: dict["heading"]?.doubleValue,
                style: style
            )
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
    case list(
        itemsBind: String?,
        dataSource: AGUIDataSource?,
        itemIdKey: String?,
        itemTemplate: AGUINode,
        emptyState: AGUINode?,
        listStyle: AGUIListStyleToken?,
        rowSeparator: AGUIRowSeparatorVisibility?,
        rowInsets: AGUIPadding?,
        rowBackground: String?,
        onItemTap: [AGUIAction]?,
        leadingSwipeActions: [AGUISwipeAction]?,
        trailingSwipeActions: [AGUISwipeAction]?
    )
    case drawer(
        detents: [AGUIDrawerDetent]?,
        detentBind: String?,
        isPresentedBind: String?,
        dismissible: Bool?,
        dragIndicator: Bool?,
        interactiveBackground: Bool?,
        cornerRadius: Double?,
        backgroundColor: String?,
        background: AGUINode?,
        footer: AGUINode?,
        children: [AGUINode]
    )
    case screenSlot(
        screenId: String?,
        screenIdBind: String?,
        data: AGUINavigationData?
    )

    // Views
    case text(text: String, lineLimit: Int?, multilineAlignment: AGUIAlignment?)
    case image(
        artifactId: String?,
        systemName: String?,
        url: String?,
        contentMode: AGUIContentMode?,
        renderingMode: AGUIImageRenderingMode?
    )
    case button(
        label: String,
        systemImage: String?,
        actions: [AGUIAction],
        role: AGUIButtonRole?
    )
    case divider
    case toggle(
        label: String,
        bind: String,
        systemImage: String?,
        toggleStyle: AGUIToggleStyleToken?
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
        autoFocus: Bool?,
        clearButton: Bool?,
        onSubmit: [AGUIAction]?
    )
    case textArea(
        placeholder: String?,
        bind: String,
        minHeight: Double?,
        autocorrectionDisabled: Bool?
    )
    case picker(
        label: String,
        options: [AGUIPickerOption],
        optionsBind: String?,
        placeholder: String?,
        bind: String,
        pickerStyle: AGUIPickerStyleToken?
    )
    case datePicker(
        label: String,
        bind: String,
        displayedComponents: [AGUIDatePickerComponent]?,
        datePickerStyle: AGUIDatePickerStyleToken?,
        minDate: String?,
        maxDate: String?
    )
    case slider(
        bind: String,
        min: Double?,
        max: Double?,
        step: Double?,
        label: String?
    )
    case link(
        label: String,
        url: String?,
        artifactId: String?,
        systemImage: String?
    )
    case map(
        latitude: Double?,
        longitude: Double?,
        latitudeDelta: Double?,
        longitudeDelta: Double?,
        markers: [AGUIMapMarker]?,
        markersBind: String?,
        polylines: [AGUIMapPolyline]?,
        polylinesBind: String?,
        mapStyle: AGUIMapStyleToken?,
        interactionModes: [AGUIMapInteractionMode]?,
        cameraMode: AGUIMapCameraMode?,
        regionBind: String?,
        showsUserLocation: Bool?,
        showsUserLocationButton: Bool?,
        showsCompass: Bool?,
        bottomInset: Double?
    )
    case webView(
        url: String?,
        artifactId: String?,
        allowsBackForwardNavigationGestures: Bool?
    )
    case progressView(
        label: String?,
        value: Double?,
        valueBind: String?,
        total: Double?,
        progressStyle: AGUIProgressStyleToken?,
        tint: String?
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
    public var styleWhen: [AGUIConditionalStyle]?
    public var visibleWhen: String?
    public var disabledWhen: String?
    public var onTap: [AGUIAction]?
    public var contextMenu: [AGUIMenuAction]?
    public var longPressTooltip: AGUILongPressTooltip?
    public var matchedGeometryId: String?
    public var transition: AGUITransition?
    public var animation: AGUIAnimation?

    public init(
        id: String? = nil,
        kind: AGUINodeKind,
        style: String? = nil,
        styles: [String]? = nil,
        inlineStyle: AGUIStyle? = nil,
        styleWhen: [AGUIConditionalStyle]? = nil,
        visibleWhen: String? = nil,
        disabledWhen: String? = nil,
        onTap: [AGUIAction]? = nil,
        contextMenu: [AGUIMenuAction]? = nil,
        longPressTooltip: AGUILongPressTooltip? = nil,
        matchedGeometryId: String? = nil,
        transition: AGUITransition? = nil,
        animation: AGUIAnimation? = nil
    ) {
        self.id = id
        self.kind = kind
        self.style = style
        self.styles = styles
        self.inlineStyle = inlineStyle
        self.styleWhen = styleWhen
        self.visibleWhen = visibleWhen
        self.disabledWhen = disabledWhen
        self.onTap = onTap
        self.contextMenu = contextMenu
        self.longPressTooltip = longPressTooltip
        self.matchedGeometryId = matchedGeometryId
        self.transition = transition
        self.animation = animation
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case type
        case style
        case styles
        case inlineStyle
        case styleWhen
        case visibleWhen
        case disabledWhen
        case onTap
        case contextMenu
        case longPressTooltip
        case matchedGeometryId
        case transitionId
        case transition
        case animation

        // Container keys
        case spacing
        case alignment
        case children
        case axis
        case showsIndicators
        case minLength

        // Drawer & screenSlot keys
        case detents
        case detentBind
        case isPresentedBind
        case dismissible
        case dragIndicator
        case interactiveBackground
        case cornerRadius
        case backgroundColor
        case background
        case footer
        case screenId
        case screenIdBind
        case data

        // List / table keys
        case itemsBind
        case dataSource
        case itemIdKey
        case itemTemplate
        case emptyState
        case listStyle
        case rowSeparator
        case rowInsets
        case rowBackground
        case onItemTap
        case leadingSwipeActions
        case trailingSwipeActions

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
        case autoFocus
        case clearButton
        case onSubmit
        case minHeight
        case options
        case optionsBind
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
        case markersBind
        case polylines
        case polylinesBind
        case mapStyle
        case interactionModes
        case cameraMode
        case regionBind
        case showsUserLocation
        case showsUserLocationButton
        case showsCompass
        case bottomInset

        // WebView keys
        case allowsBackForwardNavigationGestures

        // ProgressView keys
        case value
        case valueBind
        case total
        case progressStyle
        case tint
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id)
        self.style = try container.decodeIfPresent(String.self, forKey: .style)
        self.styles = try container.decodeIfPresent([String].self, forKey: .styles)
        self.inlineStyle = try container.decodeIfPresent(AGUIStyle.self, forKey: .inlineStyle)
        self.styleWhen = try container.decodeIfPresent([AGUIConditionalStyle].self, forKey: .styleWhen)
        self.visibleWhen = try container.decodeIfPresent(String.self, forKey: .visibleWhen)
        self.disabledWhen = try container.decodeIfPresent(String.self, forKey: .disabledWhen)
        self.onTap = try Self.decodeOptionalActions(from: container, forKey: .onTap)
        self.contextMenu = try container.decodeIfPresent([AGUIMenuAction].self, forKey: .contextMenu)
        self.longPressTooltip = try container.decodeIfPresent(AGUILongPressTooltip.self, forKey: .longPressTooltip)
        self.matchedGeometryId = try container.decodeIfPresent(String.self, forKey: .matchedGeometryId)
            ?? container.decodeIfPresent(String.self, forKey: .transitionId)
        self.transition = try container.decodeIfPresent(AGUITransition.self, forKey: .transition)
        self.animation = try container.decodeIfPresent(AGUIAnimation.self, forKey: .animation)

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

        case "list", "table":
            let itemsBind = try container.decodeIfPresent(String.self, forKey: .itemsBind)
            let dataSource = try container.decodeIfPresent(AGUIDataSource.self, forKey: .dataSource)
            let itemIdKey = try container.decodeIfPresent(String.self, forKey: .itemIdKey)
            let itemTemplate = try container.decode(AGUINode.self, forKey: .itemTemplate)
            let emptyState = try container.decodeIfPresent(AGUINode.self, forKey: .emptyState)
            let listStyle = try container.decodeIfPresent(AGUIListStyleToken.self, forKey: .listStyle)
            let rowSeparator = try container.decodeIfPresent(AGUIRowSeparatorVisibility.self, forKey: .rowSeparator)
            let rowInsets = try container.decodeIfPresent(AGUIPadding.self, forKey: .rowInsets)
            let rowBackground = try container.decodeIfPresent(String.self, forKey: .rowBackground)
            let onItemTap = try Self.decodeOptionalActions(from: container, forKey: .onItemTap)
            let leadingSwipeActions = try container.decodeIfPresent([AGUISwipeAction].self, forKey: .leadingSwipeActions)
            let trailingSwipeActions = try container.decodeIfPresent([AGUISwipeAction].self, forKey: .trailingSwipeActions)
            self.kind = .list(
                itemsBind: itemsBind,
                dataSource: dataSource,
                itemIdKey: itemIdKey,
                itemTemplate: itemTemplate,
                emptyState: emptyState,
                listStyle: listStyle,
                rowSeparator: rowSeparator,
                rowInsets: rowInsets,
                rowBackground: rowBackground,
                onItemTap: onItemTap,
                leadingSwipeActions: leadingSwipeActions,
                trailingSwipeActions: trailingSwipeActions
            )

        case "drawer", "bottomSheet":
            let detents = try container.decodeIfPresent([AGUIDrawerDetent].self, forKey: .detents)
            let detentBind = try container.decodeIfPresent(String.self, forKey: .detentBind)
            let isPresentedBind = try container.decodeIfPresent(String.self, forKey: .isPresentedBind)
            let dismissible = try container.decodeIfPresent(Bool.self, forKey: .dismissible)
            let dragIndicator = try container.decodeIfPresent(Bool.self, forKey: .dragIndicator)
            let interactiveBackground = try container.decodeIfPresent(Bool.self, forKey: .interactiveBackground)
            let cornerRadius = try container.decodeIfPresent(Double.self, forKey: .cornerRadius)
            let backgroundColor = try container.decodeIfPresent(String.self, forKey: .backgroundColor)
            let background = try container.decodeIfPresent(AGUINode.self, forKey: .background)
            let footer = try container.decodeIfPresent(AGUINode.self, forKey: .footer)
            let children = try container.decodeIfPresent([AGUINode].self, forKey: .children) ?? []
            self.kind = .drawer(
                detents: detents,
                detentBind: detentBind,
                isPresentedBind: isPresentedBind,
                dismissible: dismissible,
                dragIndicator: dragIndicator,
                interactiveBackground: interactiveBackground,
                cornerRadius: cornerRadius,
                backgroundColor: backgroundColor,
                background: background,
                footer: footer,
                children: children
            )

        case "screenSlot", "embeddedScreen":
            let screenId = try container.decodeIfPresent(String.self, forKey: .screenId)
            let screenIdBind = try container.decodeIfPresent(String.self, forKey: .screenIdBind)
            let data = try container.decodeIfPresent(AGUINavigationData.self, forKey: .data)
            self.kind = .screenSlot(
                screenId: screenId,
                screenIdBind: screenIdBind,
                data: data
            )

        case "text":
            let text = try container.decode(String.self, forKey: .text)
            let lineLimit = try container.decodeIfPresent(Int.self, forKey: .lineLimit)
            let multilineAlignment = try container.decodeIfPresent(AGUIAlignment.self, forKey: .multilineAlignment)
            self.kind = .text(text: text, lineLimit: lineLimit, multilineAlignment: multilineAlignment)

        case "image":
            let artifactId = try container.decodeIfPresent(String.self, forKey: .artifactId)
            let systemName = try container.decodeIfPresent(String.self, forKey: .systemName)
            let url = try container.decodeIfPresent(String.self, forKey: .url)
            let contentMode = try container.decodeIfPresent(AGUIContentMode.self, forKey: .contentMode)
            let renderingMode = try container.decodeIfPresent(AGUIImageRenderingMode.self, forKey: .renderingMode)
            self.kind = .image(
                artifactId: artifactId,
                systemName: systemName,
                url: url,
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
            self.kind = .button(
                label: label,
                systemImage: systemImage,
                actions: resolvedActions,
                role: role
            )

        case "divider":
            self.kind = .divider

        case "toggle":
            let label = try container.decodeIfPresent(String.self, forKey: .label) ?? ""
            let bind = try container.decode(String.self, forKey: .bind)
            let systemImage = try container.decodeIfPresent(String.self, forKey: .systemImage)
            let toggleStyle = try container.decodeIfPresent(AGUIToggleStyleToken.self, forKey: .toggleStyle)
            self.kind = .toggle(
                label: label,
                bind: bind,
                systemImage: systemImage,
                toggleStyle: toggleStyle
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
            let autoFocus = try container.decodeIfPresent(Bool.self, forKey: .autoFocus)
            let clearButton = try container.decodeIfPresent(Bool.self, forKey: .clearButton)
            let onSubmit = try Self.decodeOptionalActions(from: container, forKey: .onSubmit)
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
                autoFocus: autoFocus,
                clearButton: clearButton,
                onSubmit: onSubmit
            )

        case "textArea", "textarea":
            let placeholder = try container.decodeIfPresent(String.self, forKey: .placeholder)
            let bind = try container.decode(String.self, forKey: .bind)
            let minHeight = try container.decodeIfPresent(Double.self, forKey: .minHeight)
            let autocorrectionDisabled = try container.decodeIfPresent(Bool.self, forKey: .autocorrectionDisabled)
            self.kind = .textArea(
                placeholder: placeholder,
                bind: bind,
                minHeight: minHeight,
                autocorrectionDisabled: autocorrectionDisabled
            )

        case "picker":
            let label = try container.decodeIfPresent(String.self, forKey: .label) ?? ""
            let options = try container.decodeIfPresent([AGUIPickerOption].self, forKey: .options) ?? []
            let optionsBind = try container.decodeIfPresent(String.self, forKey: .optionsBind)
            let placeholder = try container.decodeIfPresent(String.self, forKey: .placeholder)
            let bind = try container.decode(String.self, forKey: .bind)
            let pickerStyle = try container.decodeIfPresent(AGUIPickerStyleToken.self, forKey: .pickerStyle)
            self.kind = .picker(
                label: label,
                options: options,
                optionsBind: optionsBind,
                placeholder: placeholder,
                bind: bind,
                pickerStyle: pickerStyle
            )

        case "datePicker":
            let label = try container.decodeIfPresent(String.self, forKey: .label) ?? ""
            let bind = try container.decode(String.self, forKey: .bind)
            let displayedComponents = try container.decodeIfPresent([AGUIDatePickerComponent].self, forKey: .displayedComponents)
            let datePickerStyle = try container.decodeIfPresent(AGUIDatePickerStyleToken.self, forKey: .datePickerStyle)
            let minDate = try container.decodeIfPresent(String.self, forKey: .minDate)
            let maxDate = try container.decodeIfPresent(String.self, forKey: .maxDate)
            self.kind = .datePicker(
                label: label,
                bind: bind,
                displayedComponents: displayedComponents,
                datePickerStyle: datePickerStyle,
                minDate: minDate,
                maxDate: maxDate
            )

        case "slider":
            let bind = try container.decode(String.self, forKey: .bind)
            let min = try container.decodeIfPresent(Double.self, forKey: .min)
            let max = try container.decodeIfPresent(Double.self, forKey: .max)
            let step = try container.decodeIfPresent(Double.self, forKey: .step)
            let label = try container.decodeIfPresent(String.self, forKey: .label)
            self.kind = .slider(
                bind: bind,
                min: min,
                max: max,
                step: step,
                label: label
            )

        case "link":
            let label = try container.decode(String.self, forKey: .label)
            let url = try container.decodeIfPresent(String.self, forKey: .url)
            let artifactId = try container.decodeIfPresent(String.self, forKey: .artifactId)
            let systemImage = try container.decodeIfPresent(String.self, forKey: .systemImage)
            self.kind = .link(
                label: label,
                url: url,
                artifactId: artifactId,
                systemImage: systemImage
            )

        case "map":
            let latitude = try container.decodeIfPresent(Double.self, forKey: .latitude)
            let longitude = try container.decodeIfPresent(Double.self, forKey: .longitude)
            let latitudeDelta = try container.decodeIfPresent(Double.self, forKey: .latitudeDelta)
            let longitudeDelta = try container.decodeIfPresent(Double.self, forKey: .longitudeDelta)
            let markers = try container.decodeIfPresent([AGUIMapMarker].self, forKey: .markers)
            let markersBind = try container.decodeIfPresent(String.self, forKey: .markersBind)
            let polylines = try container.decodeIfPresent([AGUIMapPolyline].self, forKey: .polylines)
            let polylinesBind = try container.decodeIfPresent(String.self, forKey: .polylinesBind)
            let mapStyle = try container.decodeIfPresent(AGUIMapStyleToken.self, forKey: .mapStyle)
            let interactionModes = try container.decodeIfPresent([AGUIMapInteractionMode].self, forKey: .interactionModes)
            let cameraMode = try container.decodeIfPresent(AGUIMapCameraMode.self, forKey: .cameraMode)
            let regionBind = try container.decodeIfPresent(String.self, forKey: .regionBind)
            let showsUserLocation = try container.decodeIfPresent(Bool.self, forKey: .showsUserLocation)
            let showsUserLocationButton = try container.decodeIfPresent(Bool.self, forKey: .showsUserLocationButton)
            let showsCompass = try container.decodeIfPresent(Bool.self, forKey: .showsCompass)
            let bottomInset = try container.decodeIfPresent(Double.self, forKey: .bottomInset)
            self.kind = .map(
                latitude: latitude,
                longitude: longitude,
                latitudeDelta: latitudeDelta,
                longitudeDelta: longitudeDelta,
                markers: markers,
                markersBind: markersBind,
                polylines: polylines,
                polylinesBind: polylinesBind,
                mapStyle: mapStyle,
                interactionModes: interactionModes,
                cameraMode: cameraMode,
                regionBind: regionBind,
                showsUserLocation: showsUserLocation,
                showsUserLocationButton: showsUserLocationButton,
                showsCompass: showsCompass,
                bottomInset: bottomInset
            )

        case "webView", "webview":
            let url = try container.decodeIfPresent(String.self, forKey: .url)
            let artifactId = try container.decodeIfPresent(String.self, forKey: .artifactId)
            let allowsBackForward = try container.decodeIfPresent(Bool.self, forKey: .allowsBackForwardNavigationGestures)
            self.kind = .webView(
                url: url,
                artifactId: artifactId,
                allowsBackForwardNavigationGestures: allowsBackForward
            )

        case "progressView", "progress":
            let label = try container.decodeIfPresent(String.self, forKey: .label)
            let value = try container.decodeIfPresent(Double.self, forKey: .value)
            let valueBind = try container.decodeIfPresent(String.self, forKey: .valueBind)
            let total = try container.decodeIfPresent(Double.self, forKey: .total)
            let progressStyle = try container.decodeIfPresent(AGUIProgressStyleToken.self, forKey: .progressStyle)
            let tint = try container.decodeIfPresent(String.self, forKey: .tint)
            self.kind = .progressView(
                label: label,
                value: value,
                valueBind: valueBind,
                total: total,
                progressStyle: progressStyle,
                tint: tint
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
        if let styleWhen, !styleWhen.isEmpty {
            try container.encode(styleWhen, forKey: .styleWhen)
        }
        try container.encodeIfPresent(visibleWhen, forKey: .visibleWhen)
        try container.encodeIfPresent(disabledWhen, forKey: .disabledWhen)
        try Self.encodeOptionalActions(onTap, to: &container, forKey: .onTap)
        if let contextMenu, !contextMenu.isEmpty {
            try container.encode(contextMenu, forKey: .contextMenu)
        }
        try container.encodeIfPresent(longPressTooltip, forKey: .longPressTooltip)
        try container.encodeIfPresent(matchedGeometryId, forKey: .matchedGeometryId)
        try container.encodeIfPresent(transition, forKey: .transition)
        try container.encodeIfPresent(animation, forKey: .animation)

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

        case .list(
            let itemsBind,
            let dataSource,
            let itemIdKey,
            let itemTemplate,
            let emptyState,
            let listStyle,
            let rowSeparator,
            let rowInsets,
            let rowBackground,
            let onItemTap,
            let leadingSwipeActions,
            let trailingSwipeActions
        ):
            try container.encode("list", forKey: .type)
            try container.encodeIfPresent(itemsBind, forKey: .itemsBind)
            try container.encodeIfPresent(dataSource, forKey: .dataSource)
            try container.encodeIfPresent(itemIdKey, forKey: .itemIdKey)
            try container.encode(itemTemplate, forKey: .itemTemplate)
            try container.encodeIfPresent(emptyState, forKey: .emptyState)
            try container.encodeIfPresent(listStyle, forKey: .listStyle)
            try container.encodeIfPresent(rowSeparator, forKey: .rowSeparator)
            try container.encodeIfPresent(rowInsets, forKey: .rowInsets)
            try container.encodeIfPresent(rowBackground, forKey: .rowBackground)
            try Self.encodeOptionalActions(onItemTap, to: &container, forKey: .onItemTap)
            if let leadingSwipeActions, !leadingSwipeActions.isEmpty {
                try container.encode(leadingSwipeActions, forKey: .leadingSwipeActions)
            }
            if let trailingSwipeActions, !trailingSwipeActions.isEmpty {
                try container.encode(trailingSwipeActions, forKey: .trailingSwipeActions)
            }

        case .drawer(
            let detents,
            let detentBind,
            let isPresentedBind,
            let dismissible,
            let dragIndicator,
            let interactiveBackground,
            let cornerRadius,
            let backgroundColor,
            let background,
            let footer,
            let children
        ):
            try container.encode("drawer", forKey: .type)
            try container.encodeIfPresent(detents, forKey: .detents)
            try container.encodeIfPresent(detentBind, forKey: .detentBind)
            try container.encodeIfPresent(isPresentedBind, forKey: .isPresentedBind)
            try container.encodeIfPresent(dismissible, forKey: .dismissible)
            try container.encodeIfPresent(dragIndicator, forKey: .dragIndicator)
            try container.encodeIfPresent(interactiveBackground, forKey: .interactiveBackground)
            try container.encodeIfPresent(cornerRadius, forKey: .cornerRadius)
            try container.encodeIfPresent(backgroundColor, forKey: .backgroundColor)
            try container.encodeIfPresent(background, forKey: .background)
            try container.encodeIfPresent(footer, forKey: .footer)
            try container.encode(children, forKey: .children)

        case .screenSlot(let screenId, let screenIdBind, let data):
            try container.encode("screenSlot", forKey: .type)
            try container.encodeIfPresent(screenId, forKey: .screenId)
            try container.encodeIfPresent(screenIdBind, forKey: .screenIdBind)
            try container.encodeIfPresent(data, forKey: .data)

        case .text(let text, let lineLimit, let multilineAlignment):
            try container.encode("text", forKey: .type)
            try container.encode(text, forKey: .text)
            try container.encodeIfPresent(lineLimit, forKey: .lineLimit)
            try container.encodeIfPresent(multilineAlignment, forKey: .multilineAlignment)

        case .image(let artifactId, let systemName, let url, let contentMode, let renderingMode):
            try container.encode("image", forKey: .type)
            try container.encodeIfPresent(artifactId, forKey: .artifactId)
            try container.encodeIfPresent(systemName, forKey: .systemName)
            try container.encodeIfPresent(url, forKey: .url)
            try container.encodeIfPresent(contentMode, forKey: .contentMode)
            try container.encodeIfPresent(renderingMode, forKey: .renderingMode)

        case .button(let label, let systemImage, let actions, let role):
            try container.encode("button", forKey: .type)
            try container.encode(label, forKey: .label)
            try container.encodeIfPresent(systemImage, forKey: .systemImage)
            if actions.count == 1, let first = actions.first {
                try container.encode(first, forKey: .action)
            } else if !actions.isEmpty {
                try container.encode(actions, forKey: .actions)
            }
            try container.encodeIfPresent(role, forKey: .role)

        case .divider:
            try container.encode("divider", forKey: .type)

        case .toggle(let label, let bind, let systemImage, let toggleStyle):
            try container.encode("toggle", forKey: .type)
            try container.encode(label, forKey: .label)
            try container.encode(bind, forKey: .bind)
            try container.encodeIfPresent(systemImage, forKey: .systemImage)
            try container.encodeIfPresent(toggleStyle, forKey: .toggleStyle)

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
            let autoFocus,
            let clearButton,
            let onSubmit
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
            try container.encodeIfPresent(autoFocus, forKey: .autoFocus)
            try container.encodeIfPresent(clearButton, forKey: .clearButton)
            try Self.encodeOptionalActions(onSubmit, to: &container, forKey: .onSubmit)

        case .textArea(let placeholder, let bind, let minHeight, let autocorrectionDisabled):
            try container.encode("textArea", forKey: .type)
            try container.encodeIfPresent(placeholder, forKey: .placeholder)
            try container.encode(bind, forKey: .bind)
            try container.encodeIfPresent(minHeight, forKey: .minHeight)
            try container.encodeIfPresent(autocorrectionDisabled, forKey: .autocorrectionDisabled)

        case .picker(let label, let options, let optionsBind, let placeholder, let bind, let pickerStyle):
            try container.encode("picker", forKey: .type)
            try container.encode(label, forKey: .label)
            if !options.isEmpty {
                try container.encode(options, forKey: .options)
            }
            try container.encodeIfPresent(optionsBind, forKey: .optionsBind)
            try container.encodeIfPresent(placeholder, forKey: .placeholder)
            try container.encode(bind, forKey: .bind)
            try container.encodeIfPresent(pickerStyle, forKey: .pickerStyle)

        case .datePicker(let label, let bind, let displayedComponents, let datePickerStyle, let minDate, let maxDate):
            try container.encode("datePicker", forKey: .type)
            try container.encode(label, forKey: .label)
            try container.encode(bind, forKey: .bind)
            try container.encodeIfPresent(displayedComponents, forKey: .displayedComponents)
            try container.encodeIfPresent(datePickerStyle, forKey: .datePickerStyle)
            try container.encodeIfPresent(minDate, forKey: .minDate)
            try container.encodeIfPresent(maxDate, forKey: .maxDate)

        case .slider(let bind, let min, let max, let step, let label):
            try container.encode("slider", forKey: .type)
            try container.encode(bind, forKey: .bind)
            try container.encodeIfPresent(min, forKey: .min)
            try container.encodeIfPresent(max, forKey: .max)
            try container.encodeIfPresent(step, forKey: .step)
            try container.encodeIfPresent(label, forKey: .label)

        case .link(let label, let url, let artifactId, let systemImage):
            try container.encode("link", forKey: .type)
            try container.encode(label, forKey: .label)
            try container.encodeIfPresent(url, forKey: .url)
            try container.encodeIfPresent(artifactId, forKey: .artifactId)
            try container.encodeIfPresent(systemImage, forKey: .systemImage)

        case .map(
            let latitude,
            let longitude,
            let latitudeDelta,
            let longitudeDelta,
            let markers,
            let markersBind,
            let polylines,
            let polylinesBind,
            let mapStyle,
            let interactionModes,
            let cameraMode,
            let regionBind,
            let showsUserLocation,
            let showsUserLocationButton,
            let showsCompass,
            let bottomInset
        ):
            try container.encode("map", forKey: .type)
            try container.encodeIfPresent(latitude, forKey: .latitude)
            try container.encodeIfPresent(longitude, forKey: .longitude)
            try container.encodeIfPresent(latitudeDelta, forKey: .latitudeDelta)
            try container.encodeIfPresent(longitudeDelta, forKey: .longitudeDelta)
            try container.encodeIfPresent(markers, forKey: .markers)
            try container.encodeIfPresent(markersBind, forKey: .markersBind)
            try container.encodeIfPresent(polylines, forKey: .polylines)
            try container.encodeIfPresent(polylinesBind, forKey: .polylinesBind)
            try container.encodeIfPresent(mapStyle, forKey: .mapStyle)
            try container.encodeIfPresent(interactionModes, forKey: .interactionModes)
            try container.encodeIfPresent(cameraMode, forKey: .cameraMode)
            try container.encodeIfPresent(regionBind, forKey: .regionBind)
            try container.encodeIfPresent(showsUserLocation, forKey: .showsUserLocation)
            try container.encodeIfPresent(showsUserLocationButton, forKey: .showsUserLocationButton)
            try container.encodeIfPresent(showsCompass, forKey: .showsCompass)
            try container.encodeIfPresent(bottomInset, forKey: .bottomInset)

        case .webView(let url, let artifactId, let allowsBackForward):
            try container.encode("webView", forKey: .type)
            try container.encodeIfPresent(url, forKey: .url)
            try container.encodeIfPresent(artifactId, forKey: .artifactId)
            try container.encodeIfPresent(allowsBackForward, forKey: .allowsBackForwardNavigationGestures)

        case .progressView(let label, let value, let valueBind, let total, let progressStyle, let tint):
            try container.encode("progressView", forKey: .type)
            try container.encodeIfPresent(label, forKey: .label)
            try container.encodeIfPresent(value, forKey: .value)
            try container.encodeIfPresent(valueBind, forKey: .valueBind)
            try container.encodeIfPresent(total, forKey: .total)
            try container.encodeIfPresent(progressStyle, forKey: .progressStyle)
            try container.encodeIfPresent(tint, forKey: .tint)

        case .unknown(let type):
            try container.encode(type, forKey: .type)
        }
    }

    /// Collects every `matchedGeometryId` declared on this node and its descendants.
    public func collectMatchedGeometryIDs() -> Set<String> {
        var ids: Set<String> = []
        collectMatchedGeometryIDs(into: &ids)
        return ids
    }

    private func collectMatchedGeometryIDs(into ids: inout Set<String>) {
        if let matchedGeometryId, !matchedGeometryId.isEmpty {
            ids.insert(matchedGeometryId)
        }
        switch kind {
        case .vstack(_, _, let children),
             .hstack(_, _, let children),
             .zstack(_, let children),
             .scroll(_, _, let children):
            for child in children {
                child.collectMatchedGeometryIDs(into: &ids)
            }
        case .list(_, _, _, let itemTemplate, let emptyState, _, _, _, _, _, _, _):
            itemTemplate.collectMatchedGeometryIDs(into: &ids)
            emptyState?.collectMatchedGeometryIDs(into: &ids)
        case .drawer(_, _, _, _, _, _, _, _, let background, let footer, let children):
            background?.collectMatchedGeometryIDs(into: &ids)
            footer?.collectMatchedGeometryIDs(into: &ids)
            for child in children {
                child.collectMatchedGeometryIDs(into: &ids)
            }
        default:
            break
        }
    }

    private static func decodeOptionalActions(
        from container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) throws -> [AGUIAction]? {
        guard container.contains(key) else { return nil }
        if let list = try? container.decode([AGUIAction].self, forKey: key) {
            return list
        }
        if let single = try? container.decode(AGUIAction.self, forKey: key) {
            return [single]
        }
        return try container.decode([AGUIAction].self, forKey: key)
    }

    private static func encodeOptionalActions(
        _ actions: [AGUIAction]?,
        to container: inout KeyedEncodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) throws {
        guard let actions, !actions.isEmpty else { return }
        if actions.count == 1, let first = actions.first {
            try container.encode(first, forKey: key)
        } else {
            try container.encode(actions, forKey: key)
        }
    }
}
