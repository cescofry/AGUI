import XCTest
@testable import AGUI

final class AGUIPhase4PermissionsAndMapTests: XCTestCase {
    func testPermissionsLocationActionsAndLiveMapCodableRoundTrip() throws {
        let json = """
        {
          "schemaVersion": "0.3",
          "id": "map-phase4",
          "title": "Live Map Demo",
          "permissions": [
            {
              "type": "locationWhenInUse",
              "purpose": "Display your current location and nearby markers."
            }
          ],
          "root": {
            "type": "vstack",
            "children": [
              {
                "type": "map",
                "latitude": 37.7749,
                "longitude": -122.4194,
                "markersBind": "liveMarkers",
                "polylinesBind": "liveRoutes",
                "cameraMode": "fitMarkers",
                "regionBind": "mapRegion",
                "showsUserLocation": true,
                "showsUserLocationButton": true,
                "showsCompass": true,
                "bottomInset": 240,
                "polylines": [
                  {
                    "id": "route-1",
                    "coordinates": [
                      { "latitude": 37.7749, "longitude": -122.4194 },
                      { "latitude": 37.7897, "longitude": -122.4014 }
                    ],
                    "color": "#111111",
                    "lineWidth": 4,
                    "dashed": true
                  }
                ],
                "markers": [
                  {
                    "id": "unit-1",
                    "title": "Unit",
                    "subtitle": "2 min",
                    "latitude": 37.779,
                    "longitude": -122.41,
                    "systemImage": "location.north.fill",
                    "tint": "#111111",
                    "heading": 45,
                    "style": "icon"
                  }
                ]
              },
              {
                "type": "button",
                "label": "Enable Location",
                "actions": [
                  {
                    "type": "requestPermission",
                    "permission": "locationWhenInUse",
                    "statusKey": "locStatus",
                    "onGranted": { "type": "startLocationUpdates", "targetKey": "userCoord" },
                    "onDenied": { "type": "setState", "key": "deniedFlag", "value": true }
                  },
                  {
                    "type": "fetchCurrentLocation",
                    "targetKey": "singleFix",
                    "onSuccess": { "type": "setState", "key": "gotFix", "value": true }
                  },
                  { "type": "stopLocationUpdates" }
                ]
              }
            ]
          }
        }
        """

        let doc = try AGUICoder.decode(json)
        XCTAssertEqual(doc.permissions.count, 1)
        XCTAssertEqual(doc.permissions[0].type, .locationWhenInUse)

        guard case .vstack(_, _, let children) = doc.root.kind else {
            return XCTFail("Expected vstack root")
        }
        if case .map(
            _,
            _,
            _,
            _,
            let markers,
            let markersBind,
            let polylines,
            let polylinesBind,
            _,
            _,
            let cameraMode,
            let regionBind,
            let showsUserLocation,
            let showsUserLocationButton,
            let showsCompass,
            let bottomInset
        ) = children[0].kind {
            XCTAssertEqual(markersBind, "liveMarkers")
            XCTAssertEqual(polylinesBind, "liveRoutes")
            XCTAssertEqual(cameraMode, .fitMarkers)
            XCTAssertEqual(regionBind, "mapRegion")
            XCTAssertEqual(showsUserLocation, true)
            XCTAssertEqual(showsUserLocationButton, true)
            XCTAssertEqual(showsCompass, true)
            XCTAssertEqual(bottomInset, 240)
            XCTAssertEqual(markers?.first?.heading, 45)
            XCTAssertEqual(markers?.first?.style, .icon)
            XCTAssertEqual(polylines?.first?.dashed, true)
        } else {
            XCTFail("Expected map node")
        }

        let roundTripped = try AGUICoder.decode(try AGUICoder.encode(doc))
        XCTAssertEqual(doc, roundTripped)
    }

    func testDynamicMapMarkersPolylinesAndBoundingRegionCalculator() throws {
        let dynamicMarkers = AGUIMapMarker.fromStateValues([
            .object([
                "id": .string("pickup"),
                "title": .string("Pickup"),
                "lat": .double(37.7749),
                "lng": .double(-122.4194),
                "style": .string("pin"),
                "tint": .string("#05944F")
            ]),
            .object([
                "id": .string("dropoff"),
                "title": .string("Dropoff"),
                "subtitle": .string("8 min"),
                "latitude": .double(37.7955),
                "longitude": .double(-122.3937),
                "style": .string("pill")
            ]),
            .null
        ])
        XCTAssertEqual(dynamicMarkers.count, 2)
        XCTAssertEqual(dynamicMarkers[0].style, .pin)
        XCTAssertEqual(dynamicMarkers[1].subtitle, "8 min")

        let dynamicPolylines = AGUIMapPolyline.fromStateValues([
            .object([
                "id": .string("activeRoute"),
                "color": .string("#276EF1"),
                "lineWidth": .double(5),
                "coordinates": .array([
                    .object(["latitude": .double(37.7749), "longitude": .double(-122.4194)]),
                    .object(["latitude": .double(37.7955), "longitude": .double(-122.3937)])
                ])
            ])
        ])
        XCTAssertEqual(dynamicPolylines.count, 1)
        XCTAssertEqual(dynamicPolylines[0].coordinates.count, 2)

        let coords = dynamicMarkers.map { AGUIMapCoordinate(latitude: $0.latitude, longitude: $0.longitude) }
        let region = try XCTUnwrap(AGUIMapRegionCalculator.boundingRegion(for: coords))
        XCTAssertEqual(region.latitude, (37.7749 + 37.7955) / 2.0, accuracy: 0.0001)
        XCTAssertEqual(region.longitude, (-122.4194 + -122.3937) / 2.0, accuracy: 0.0001)
        XCTAssertGreaterThan(region.latitudeDelta, 37.7955 - 37.7749)
        XCTAssertGreaterThan(region.longitudeDelta, -122.3937 - (-122.4194))
    }

    func testPerMiniAppPermissionIsolationRevocationAndLifecycleCleanup() throws {
        let suiteName = "com.agui.tests.permissions.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let mockLocation = MockLocationProvider()
        let manager = AGUIPermissionManager(locationProvider: mockLocation, userDefaults: defaults)

        let declared: [AGUIPermissionDeclaration] = [
            AGUIPermissionDeclaration(type: .locationWhenInUse, purpose: "Show nearby map items.")
        ]
        let docA = AGUIDocument(
            id: "mini-app-a",
            title: "App A",
            permissions: declared,
            root: AGUINode(kind: .text(text: "A", lineLimit: nil, multilineAlignment: nil))
        )
        let docAScreen = AGUIDocument(
            id: "mini-app-a#map",
            title: "App A Map",
            permissions: declared,
            root: AGUINode(kind: .text(text: "A Map", lineLimit: nil, multilineAlignment: nil))
        )
        let docB = AGUIDocument(
            id: "mini-app-b",
            title: "App B",
            permissions: declared,
            root: AGUINode(kind: .text(text: "B", lineLimit: nil, multilineAlignment: nil))
        )
        let undeclaredDoc = AGUIDocument(
            id: "mini-app-c",
            title: "App C",
            permissions: [],
            root: AGUINode(kind: .text(text: "C", lineLimit: nil, multilineAlignment: nil))
        )

        // 1. Undeclared permission is immediately denied without showing a prompt
        let storeC = AGUIStateStore(initialValues: ["status": .string("")])
        let ctxC = AGUIActionExecutionContext(document: undeclaredDoc, permissionManager: manager)
        storeC.execute(
            .requestPermission(permission: .locationWhenInUse, statusKey: "status", onGranted: nil, onDenied: nil),
            context: ctxC
        )
        XCTAssertNil(manager.pendingPrompt)
        XCTAssertEqual(storeC["status"], .string("denied"))

        // 2. Requesting for Mini-App A opens mini-app consent prompt first (does NOT call OS yet)
        let storeA = AGUIStateStore(initialValues: ["status": .string(""), "granted": .bool(false)])
        let ctxA = AGUIActionExecutionContext(document: docA, permissionManager: manager)
        storeA.activate(lifecycle: nil, context: ctxA)
        storeA.execute(
            .requestPermission(
                permission: .locationWhenInUse,
                statusKey: "status",
                onGranted: [
                    .setState(key: "granted", value: .bool(true)),
                    .startLocationUpdates(targetKey: "myLoc")
                ],
                onDenied: nil
            ),
            context: ctxA
        )
        XCTAssertEqual(manager.pendingPrompt?.appId, "mini-app-a")
        XCTAssertEqual(mockLocation.osAuthRequests, 0)

        // 3. User taps Allow -> persists grant for App A, escalates to OS authorization
        manager.resolvePendingPrompt(allow: true)
        XCTAssertNil(manager.pendingPrompt)
        XCTAssertEqual(mockLocation.osAuthRequests, 1)

        // OS grants permission
        mockLocation.simulateAuthorization(.authorized)
        XCTAssertEqual(storeA["status"], .string("authorized"))
        XCTAssertEqual(storeA["granted"], .bool(true))
        XCTAssertTrue(mockLocation.isUpdatingLocation)

        // Embedded screen of App A shares the grant
        XCTAssertTrue(manager.isAuthorized(.locationWhenInUse, appId: docAScreen.id, declaredPermissions: declared))

        // Mini-App B remains unauthorized & receives redacted $location!
        XCTAssertFalse(manager.isAuthorized(.locationWhenInUse, appId: docB.id, declaredPermissions: declared))
        let storeB = AGUIStateStore()
        let ctxB = AGUIActionExecutionContext(document: docB, permissionManager: manager)
        storeB.activate(lifecycle: nil, context: ctxB)

        // 4. Simulate GPS fix -> App A sees coordinates, App B sees null coordinates
        mockLocation.simulateLocation(AGUILocationSample(latitude: 37.7749, longitude: -122.4194, accuracy: 5))
        XCTAssertEqual(storeA.value(forPath: "$location.authorized"), .bool(true))
        XCTAssertEqual(storeA.value(forPath: "$location.latitude"), .double(37.7749))
        XCTAssertEqual(storeA.value(forPath: "myLoc.longitude"), .double(-122.4194))
        XCTAssertEqual(storeB.value(forPath: "$location.authorized"), .bool(false))
        XCTAssertEqual(storeB.value(forPath: "$location.latitude"), .null)

        // 5. Revoking App A's permission stops location updates & redacts $location immediately
        let revBefore = manager.revision
        manager.revokePermission(.locationWhenInUse, appId: docA.id)
        XCTAssertGreaterThan(manager.revision, revBefore)
        XCTAssertFalse(mockLocation.isUpdatingLocation)
        XCTAssertEqual(storeA.value(forPath: "$location.authorized"), .bool(false))
        XCTAssertEqual(storeA.value(forPath: "$location.latitude"), .null)

        // 6. Re-granting and deactivating screen auto-stops updates
        manager.setMiniAppGrant(.authorized, for: .locationWhenInUse, appId: docA.id)
        storeA.execute(.startLocationUpdates(targetKey: nil), context: ctxA)
        XCTAssertTrue(mockLocation.isUpdatingLocation)
        storeA.deactivate(lifecycle: nil, context: ctxA)
        XCTAssertFalse(mockLocation.isUpdatingLocation)
    }
}

private final class MockLocationProvider: AGUILocationProviding {
    var osAuthorizationStatus: AGUIPermissionStatus = .notDetermined
    var lastLocation: AGUILocationSample?
    var onAuthorizationChange: ((AGUIPermissionStatus) -> Void)?
    var onLocationUpdate: ((AGUILocationSample) -> Void)?
    var onLocationError: ((String) -> Void)?

    var osAuthRequests = 0
    var isUpdatingLocation = false

    func requestOSAuthorization() {
        osAuthRequests += 1
    }

    func startUpdatingLocation() {
        isUpdatingLocation = true
    }

    func stopUpdatingLocation() {
        isUpdatingLocation = false
    }

    func requestSingleLocation() {
        if let lastLocation {
            onLocationUpdate?(lastLocation)
        }
    }

    func simulateAuthorization(_ status: AGUIPermissionStatus) {
        osAuthorizationStatus = status
        onAuthorizationChange?(status)
    }

    func simulateLocation(_ sample: AGUILocationSample) {
        lastLocation = sample
        onLocationUpdate?(sample)
    }
}
