import SwiftUI

#if canImport(MapKit)
import MapKit
#endif

/// Pure geometry helper for computing a padded bounding region covering markers and route polylines.
public enum AGUIMapRegionCalculator {
    public struct Region: Equatable, Sendable {
        public let latitude: Double
        public let longitude: Double
        public let latitudeDelta: Double
        public let longitudeDelta: Double
    }

    public static func boundingRegion(
        for coordinates: [AGUIMapCoordinate],
        minSpan: Double = 0.008,
        paddingFactor: Double = 1.45
    ) -> Region? {
        guard !coordinates.isEmpty else { return nil }

        var minLat = Double.greatestFiniteMagnitude
        var maxLat = -Double.greatestFiniteMagnitude
        var minLon = Double.greatestFiniteMagnitude
        var maxLon = -Double.greatestFiniteMagnitude

        for coord in coordinates {
            let lat = min(max(coord.latitude, -90), 90)
            let lon = min(max(coord.longitude, -180), 180)
            minLat = min(minLat, lat)
            maxLat = max(maxLat, lat)
            minLon = min(minLon, lon)
            maxLon = max(maxLon, lon)
        }

        let centerLat = (minLat + maxLat) / 2.0
        let centerLon = (minLon + maxLon) / 2.0
        let latSpan = max((maxLat - minLat) * paddingFactor, minSpan)
        let lonSpan = max((maxLon - minLon) * paddingFactor, minSpan)

        return Region(
            latitude: centerLat,
            longitude: centerLon,
            latitudeDelta: min(latSpan, 180.0),
            longitudeDelta: min(lonSpan, 360.0)
        )
    }
}

private struct IdentifiableMapMarker: Identifiable {
    let id: String
    let marker: AGUIMapMarker
}

private struct IdentifiableMapPolyline: Identifiable {
    let id: String
    let polyline: AGUIMapPolyline
}

struct AGUIMapView: View {
    let latitude: Double?
    let longitude: Double?
    let latitudeDelta: Double?
    let longitudeDelta: Double?
    let markers: [AGUIMapMarker]?
    let markersBind: String?
    let polylines: [AGUIMapPolyline]?
    let polylinesBind: String?
    let mapStyle: AGUIMapStyleToken?
    let interactionModes: [AGUIMapInteractionMode]?
    let cameraMode: AGUIMapCameraMode?
    let regionBind: String?
    let showsUserLocation: Bool?
    let showsUserLocationButton: Bool?
    let showsCompass: Bool?
    let bottomInset: Double?
    let document: AGUIDocument
    let style: AGUIStyle
    let store: AGUIStateStore
    let scope: AGUIEvaluationScope
    let permissionManager: AGUIPermissionManager

    @Environment(\.aguiDrawerBottomInset) private var drawerBottomInset
    @Environment(\.aguiTopSafeAreaInset) private var inheritedTopSafeAreaInset

    #if canImport(MapKit)
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var hasInitializedCamera = false
    #endif

    private var resolvedTopControlInset: Double? {
        guard let ignores = style.ignoresSafeArea,
              ignores.swiftUIEdgeSet.contains(.top) else {
            return nil
        }
        if inheritedTopSafeAreaInset > 0 {
            return Double(inheritedTopSafeAreaInset) + 12
        }
        #if os(iOS)
        return 62
        #else
        return 10
        #endif
    }

    private var defaultMinHeight: CGFloat? {
        (style.height == nil && style.maxHeight == nil) ? 220 : nil
    }

    private var resolvedMarkers: [AGUIMapMarker] {
        if let markersBind, !markersBind.isEmpty,
           let array = store.value(forPath: markersBind, scope: scope)?.arrayValue {
            return AGUIMapMarker.fromStateValues(array)
        }
        return markers ?? []
    }

    private var resolvedPolylines: [AGUIMapPolyline] {
        if let polylinesBind, !polylinesBind.isEmpty,
           let array = store.value(forPath: polylinesBind, scope: scope)?.arrayValue {
            return AGUIMapPolyline.fromStateValues(array)
        }
        return polylines ?? []
    }

    private var identifiableMarkers: [IdentifiableMapMarker] {
        var counts: [String: Int] = [:]
        return resolvedMarkers.map { marker in
            let base = marker.resolvedID
            let seen = counts[base, default: 0]
            counts[base] = seen + 1
            let uid = seen == 0 ? base : "\(base)#\(seen)"
            return IdentifiableMapMarker(id: uid, marker: marker)
        }
    }

    private var identifiablePolylines: [IdentifiableMapPolyline] {
        var counts: [String: Int] = [:]
        return resolvedPolylines.map { polyline in
            let base = polyline.resolvedID
            let seen = counts[base, default: 0]
            counts[base] = seen + 1
            let uid = seen == 0 ? base : "\(base)#\(seen)"
            return IdentifiableMapPolyline(id: uid, polyline: polyline)
        }
    }

    /// Strict per-mini-app location gate: `UserAnnotation` only renders when THIS mini-app is authorized.
    private var canShowUserLocation: Bool {
        _ = permissionManager.revision
        guard showsUserLocation == true else { return false }
        return permissionManager.isAuthorized(
            .locationWhenInUse,
            appId: document.id,
            declaredPermissions: document.permissions
        )
    }

    private var resolvedBoundRegion: AGUIMapRegionCalculator.Region? {
        guard let regionBind, !regionBind.isEmpty,
              case .object(let dict) = store.value(forPath: regionBind, scope: scope),
              let lat = dict["latitude"]?.doubleValue ?? dict["lat"]?.doubleValue,
              let lon = dict["longitude"]?.doubleValue ?? dict["lng"]?.doubleValue ?? dict["lon"]?.doubleValue else {
            return nil
        }
        let latDelta = max(dict["latitudeDelta"]?.doubleValue ?? latitudeDelta ?? 0.03, 0.0005)
        let lonDelta = max(dict["longitudeDelta"]?.doubleValue ?? longitudeDelta ?? 0.03, 0.0005)
        return AGUIMapRegionCalculator.Region(
            latitude: min(max(lat, -90), 90),
            longitude: min(max(lon, -180), 180),
            latitudeDelta: latDelta,
            longitudeDelta: lonDelta
        )
    }

    private var allAnnotationCoordinates: [AGUIMapCoordinate] {
        var coords: [AGUIMapCoordinate] = resolvedMarkers.map {
            AGUIMapCoordinate(latitude: $0.latitude, longitude: $0.longitude)
        }
        for line in resolvedPolylines {
            coords.append(contentsOf: line.coordinates)
        }
        return coords
    }

    private var cameraTriggerToken: String {
        let mode = cameraMode ?? .manual
        switch mode {
        case .fitMarkers:
            let coords = allAnnotationCoordinates
            if let fit = AGUIMapRegionCalculator.boundingRegion(for: coords) {
                return "fit:\(fit.latitude.rounded(toPlaces: 5)),\(fit.longitude.rounded(toPlaces: 5)),\(fit.latitudeDelta.rounded(toPlaces: 5)),\(fit.longitudeDelta.rounded(toPlaces: 5))"
            }
            return "fit:empty"

        case .region:
            if let reg = resolvedBoundRegion {
                return "reg:\(reg.latitude.rounded(toPlaces: 5)),\(reg.longitude.rounded(toPlaces: 5)),\(reg.latitudeDelta.rounded(toPlaces: 5)),\(reg.longitudeDelta.rounded(toPlaces: 5))"
            }
            return "reg:static"

        case .followUser:
            return "user:\(canShowUserLocation)"

        case .manual:
            if let reg = resolvedBoundRegion {
                return "manual-reg:\(reg.latitude.rounded(toPlaces: 5)),\(reg.longitude.rounded(toPlaces: 5)),\(reg.latitudeDelta.rounded(toPlaces: 5)),\(reg.longitudeDelta.rounded(toPlaces: 5))"
            }
            return "manual:static"
        }
    }

    var body: some View {
        #if canImport(MapKit)
        Map(position: $cameraPosition, interactionModes: resolvedInteractionModes) {
            if canShowUserLocation {
                UserAnnotation()
            }

            ForEach(identifiablePolylines) { entry in
                polylineContent(for: entry.polyline)
            }

            ForEach(identifiableMarkers) { entry in
                markerContent(for: entry.marker)
            }
        }
        .mapStyle(resolvedMapStyle)
        .mapControls {
            if showsUserLocationButton == true && canShowUserLocation {
                MapUserLocationButton()
            }
            if showsCompass == true {
                MapCompass()
            }
        }
        .modifier(OptionalMapSafeAreaPaddingModifier(
            topInset: resolvedTopControlInset,
            bottomInset: max(Double(drawerBottomInset), bottomInset ?? 0)
        ))
        .frame(minHeight: defaultMinHeight)
        .onAppear {
            if !hasInitializedCamera {
                hasInitializedCamera = true
                cameraPosition = computeDesiredCameraPosition()
            }
        }
        .onChange(of: cameraTriggerToken) { _, _ in
            let nextPosition = computeDesiredCameraPosition()
            withAnimation(.easeInOut(duration: 0.45)) {
                cameraPosition = nextPosition
            }
        }
        #else
        VStack(spacing: 6) {
            Image(systemName: "map")
                .font(.title2)
            Text("Map unavailable on this platform")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: defaultMinHeight ?? 160)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
        #endif
    }

    #if canImport(MapKit)
    private var staticInitialPosition: MapCameraPosition {
        if let reg = resolvedBoundRegion {
            return makeCameraPosition(from: reg)
        }
        if let latitude, let longitude {
            let clampedLat = min(max(latitude, -90), 90)
            let clampedLon = min(max(longitude, -180), 180)
            let span = MKCoordinateSpan(
                latitudeDelta: max(latitudeDelta ?? 0.05, 0.0005),
                longitudeDelta: max(longitudeDelta ?? 0.05, 0.0005)
            )
            let region = MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: clampedLat, longitude: clampedLon),
                span: span
            )
            return .region(region)
        }
        return .automatic
    }

    private func computeDesiredCameraPosition() -> MapCameraPosition {
        switch cameraMode ?? .manual {
        case .fitMarkers:
            if let fit = AGUIMapRegionCalculator.boundingRegion(for: allAnnotationCoordinates) {
                return makeCameraPosition(from: fit)
            }
            return staticInitialPosition

        case .region:
            if let reg = resolvedBoundRegion {
                return makeCameraPosition(from: reg)
            }
            return staticInitialPosition

        case .followUser:
            if canShowUserLocation {
                return .userLocation(fallback: staticInitialPosition)
            }
            return staticInitialPosition

        case .manual:
            return staticInitialPosition
        }
    }

    private func makeCameraPosition(from reg: AGUIMapRegionCalculator.Region) -> MapCameraPosition {
        let region = MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: reg.latitude, longitude: reg.longitude),
            span: MKCoordinateSpan(latitudeDelta: reg.latitudeDelta, longitudeDelta: reg.longitudeDelta)
        )
        return .region(region)
    }

    private var resolvedMapStyle: MapStyle {
        switch mapStyle {
        case .imagery:
            return .imagery
        case .hybrid:
            return .hybrid
        case .standard, .none:
            return .standard
        }
    }

    private var resolvedInteractionModes: MapInteractionModes {
        guard let interactionModes, !interactionModes.isEmpty else {
            return .all
        }
        var modes: MapInteractionModes = []
        for mode in interactionModes {
            switch mode {
            case .pan:
                modes.insert(.pan)
            case .zoom:
                modes.insert(.zoom)
            case .rotate:
                modes.insert(.rotate)
            case .pitch:
                modes.insert(.pitch)
            case .all:
                modes.insert(.all)
            case .none:
                return []
            }
        }
        return modes
    }

    @MapContentBuilder
    private func polylineContent(for polyline: AGUIMapPolyline) -> some MapContent {
        let coords = polyline.coordinates.map {
            CLLocationCoordinate2D(
                latitude: min(max($0.latitude, -90), 90),
                longitude: min(max($0.longitude, -180), 180)
            )
        }
        let strokeColor = polyline.color
            .flatMap { AGUIColorParser.color(from: store.interpolate($0, scope: scope)) }
            ?? Color.primary
        let width = CGFloat(max(polyline.lineWidth ?? 4, 1))
        let dash: [CGFloat] = polyline.dashed == true ? [8, 6] : []
        MapPolyline(coordinates: coords)
            .stroke(strokeColor, style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round, dash: dash))
    }

    @MapContentBuilder
    private func markerContent(for marker: AGUIMapMarker) -> some MapContent {
        let coordinate = CLLocationCoordinate2D(
            latitude: min(max(marker.latitude, -90), 90),
            longitude: min(max(marker.longitude, -180), 180)
        )
        let resolvedTitle = store.interpolate(marker.title, scope: scope)
        let resolvedSubtitle = marker.subtitle.map { store.interpolate($0, scope: scope) }
        let tintColor = marker.tint.flatMap { AGUIColorParser.color(from: store.interpolate($0, scope: scope)) }

        switch marker.style ?? .marker {
        case .marker:
            if let systemImage = marker.systemImage, !systemImage.isEmpty {
                let icon = store.interpolate(systemImage, scope: scope)
                if let tintColor {
                    Marker(resolvedTitle, systemImage: icon, coordinate: coordinate)
                        .tint(tintColor)
                } else {
                    Marker(resolvedTitle, systemImage: icon, coordinate: coordinate)
                }
            } else {
                if let tintColor {
                    Marker(resolvedTitle, coordinate: coordinate)
                        .tint(tintColor)
                } else {
                    Marker(resolvedTitle, coordinate: coordinate)
                }
            }

        case .icon:
            Annotation(resolvedTitle, coordinate: coordinate) {
                ZStack {
                    Circle()
                        .fill(tintColor ?? Color.primary)
                        .frame(width: 34, height: 34)
                        .shadow(color: .black.opacity(0.24), radius: 4, x: 0, y: 2)
                    Image(systemName: store.interpolate(marker.systemImage ?? "location.north.fill", scope: scope))
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(.white)
                        .rotationEffect(.degrees(marker.heading ?? 0))
                }
            }

        case .pill:
            Annotation("", coordinate: coordinate) {
                VStack(spacing: 2) {
                    if !resolvedTitle.isEmpty {
                        Text(resolvedTitle)
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                    }
                    if let resolvedSubtitle, !resolvedSubtitle.isEmpty {
                        Text(resolvedSubtitle)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(tintColor ?? Color.black, in: Capsule())
                .shadow(color: .black.opacity(0.22), radius: 4, x: 0, y: 2)
            }

        case .pin:
            Annotation(resolvedTitle, coordinate: coordinate) {
                Circle()
                    .fill(tintColor ?? Color.primary)
                    .frame(width: 16, height: 16)
                    .overlay(Circle().stroke(Color.white, lineWidth: 3))
                    .shadow(color: .black.opacity(0.25), radius: 3, x: 0, y: 1)
            }
        }
    }
    #endif
}

private struct OptionalMapSafeAreaPaddingModifier: ViewModifier {
    let topInset: Double?
    let bottomInset: Double?

    @ViewBuilder
    func body(content: Content) -> some View {
        content
            .modifier(SingleEdgeSafeAreaPaddingModifier(edge: .top, inset: topInset))
            .modifier(SingleEdgeSafeAreaPaddingModifier(edge: .bottom, inset: bottomInset))
    }
}

private struct SingleEdgeSafeAreaPaddingModifier: ViewModifier {
    let edge: Edge.Set
    let inset: Double?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let inset, inset > 0 {
            content.safeAreaPadding(edge, CGFloat(inset))
        } else {
            content
        }
    }
}

private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let factor = pow(10.0, Double(places))
        return (self * factor).rounded() / factor
    }
}
