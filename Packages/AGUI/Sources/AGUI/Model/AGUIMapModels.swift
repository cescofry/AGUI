import Foundation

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
