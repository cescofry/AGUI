import SwiftUI

#if canImport(MapKit)
import MapKit
#endif

struct AGUIMapView: View {
    let latitude: Double?
    let longitude: Double?
    let latitudeDelta: Double?
    let longitudeDelta: Double?
    let markers: [AGUIMapMarker]?
    let mapStyle: AGUIMapStyleToken?
    let interactionModes: [AGUIMapInteractionMode]?
    let style: AGUIStyle
    let store: AGUIStateStore

    private var defaultMinHeight: CGFloat? {
        (style.height == nil && style.maxHeight == nil) ? 220 : nil
    }

    var body: some View {
        #if canImport(MapKit)
        Map(initialPosition: initialPosition, interactionModes: resolvedInteractionModes) {
            ForEach(Array((markers ?? []).enumerated()), id: \.offset) { _, marker in
                markerContent(for: marker)
            }
        }
        .mapStyle(resolvedMapStyle)
        .frame(minHeight: defaultMinHeight)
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
    private var initialPosition: MapCameraPosition {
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
    private func markerContent(for marker: AGUIMapMarker) -> some MapContent {
        let coordinate = CLLocationCoordinate2D(
            latitude: min(max(marker.latitude, -90), 90),
            longitude: min(max(marker.longitude, -180), 180)
        )
        let resolvedTitle = store.interpolate(marker.title)
        let tintColor = marker.tint.flatMap { AGUIColorParser.color(from: $0) }

        if let systemImage = marker.systemImage, !systemImage.isEmpty {
            if let tintColor {
                Marker(resolvedTitle, systemImage: systemImage, coordinate: coordinate)
                    .tint(tintColor)
            } else {
                Marker(resolvedTitle, systemImage: systemImage, coordinate: coordinate)
            }
        } else {
            if let tintColor {
                Marker(resolvedTitle, coordinate: coordinate)
                    .tint(tintColor)
            } else {
                Marker(resolvedTitle, coordinate: coordinate)
            }
        }
    }
    #endif
}
