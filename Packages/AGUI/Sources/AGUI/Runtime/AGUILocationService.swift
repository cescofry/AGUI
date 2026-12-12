import Foundation
#if canImport(CoreLocation)
import CoreLocation
#endif

/// Snapshot of a user's geographic location exposed to authorized AGUI mini-apps.
public struct AGUILocationSample: Equatable, Sendable {
    public var latitude: Double
    public var longitude: Double
    public var accuracy: Double
    public var heading: Double?
    public var timestamp: Date

    public init(
        latitude: Double,
        longitude: Double,
        accuracy: Double = 0,
        heading: Double? = nil,
        timestamp: Date = Date()
    ) {
        self.latitude = latitude
        self.longitude = longitude
        self.accuracy = accuracy
        self.heading = heading
        self.timestamp = timestamp
    }

    public var aguiObject: [String: AGUIValue] {
        var dict: [String: AGUIValue] = [
            "latitude": .double(latitude),
            "longitude": .double(longitude),
            "accuracy": .double(accuracy),
            "timestamp": .double(timestamp.timeIntervalSince1970)
        ]
        if let heading {
            dict["heading"] = .double(heading)
        } else {
            dict["heading"] = .null
        }
        return dict
    }
}

/// Abstraction over OS location services so unit tests can simulate authorization transitions and GPS updates.
public protocol AGUILocationProviding: AnyObject {
    var osAuthorizationStatus: AGUIPermissionStatus { get }
    var lastLocation: AGUILocationSample? { get }
    var onAuthorizationChange: ((AGUIPermissionStatus) -> Void)? { get set }
    var onLocationUpdate: ((AGUILocationSample) -> Void)? { get set }
    var onLocationError: ((String) -> Void)? { get set }

    func requestOSAuthorization()
    func startUpdatingLocation()
    func stopUpdatingLocation()
    func requestSingleLocation()
}

/// Default `CoreLocation`-backed location provider for iOS and macOS.
public final class AGUICoreLocationProvider: NSObject, AGUILocationProviding {
    public var onAuthorizationChange: ((AGUIPermissionStatus) -> Void)?
    public var onLocationUpdate: ((AGUILocationSample) -> Void)?
    public var onLocationError: ((String) -> Void)?
    public private(set) var lastLocation: AGUILocationSample?

    #if canImport(CoreLocation)
    private let manager: CLLocationManager

    public override init() {
        self.manager = CLLocationManager()
        super.init()
        self.manager.delegate = self
        self.manager.desiredAccuracy = kCLLocationAccuracyBest
        if let existing = manager.location {
            self.lastLocation = Self.makeSample(from: existing)
        }
    }

    public var osAuthorizationStatus: AGUIPermissionStatus {
        Self.mapStatus(manager.authorizationStatus)
    }

    public func requestOSAuthorization() {
        manager.requestWhenInUseAuthorization()
    }

    public func startUpdatingLocation() {
        manager.startUpdatingLocation()
    }

    public func stopUpdatingLocation() {
        manager.stopUpdatingLocation()
    }

    public func requestSingleLocation() {
        manager.requestLocation()
    }

    private static func mapStatus(_ status: CLAuthorizationStatus) -> AGUIPermissionStatus {
        switch status {
        case .notDetermined:
            return .notDetermined
        case .restricted:
            return .restricted
        case .denied:
            return .denied
        #if os(iOS)
        case .authorizedWhenInUse, .authorizedAlways:
            return .authorized
        #elseif os(macOS)
        case .authorizedAlways:
            return .authorized
        #endif
        @unknown default:
            return .denied
        }
    }

    private static func makeSample(from location: CLLocation) -> AGUILocationSample {
        AGUILocationSample(
            latitude: location.coordinate.latitude,
            longitude: location.coordinate.longitude,
            accuracy: location.horizontalAccuracy,
            heading: location.course >= 0 ? location.course : nil,
            timestamp: location.timestamp
        )
    }
    #else
    public override init() {
        super.init()
    }

    public var osAuthorizationStatus: AGUIPermissionStatus { .restricted }
    public func requestOSAuthorization() { onAuthorizationChange?(.restricted) }
    public func startUpdatingLocation() {}
    public func stopUpdatingLocation() {}
    public func requestSingleLocation() { onLocationError?("Location services are unavailable on this platform.") }
    #endif
}

#if canImport(CoreLocation)
extension AGUICoreLocationProvider: CLLocationManagerDelegate {
    public func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let mapped = Self.mapStatus(manager.authorizationStatus)
        onAuthorizationChange?(mapped)
    }

    public func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        let sample = Self.makeSample(from: latest)
        lastLocation = sample
        onLocationUpdate?(sample)
    }

    public func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        onLocationError?(error.localizedDescription)
    }
}
#endif
