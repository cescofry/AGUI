import Foundation
import Observation

/// Pending in-app consent prompt presented to the user before granting a capability to a specific mini-app.
public struct AGUIPermissionPromptRequest: Identifiable, Equatable, Sendable {
    public let id: UUID
    public let appId: String
    public let appTitle: String
    public let permission: AGUIPermissionType
    public let purpose: String

    public init(
        id: UUID = UUID(),
        appId: String,
        appTitle: String,
        permission: AGUIPermissionType,
        purpose: String
    ) {
        self.id = id
        self.appId = appId
        self.appTitle = appTitle
        self.permission = permission
        self.purpose = purpose
    }
}

/// Manages strictly per-mini-app capability grants intersected with OS authorization.
///
/// Security model:
/// 1. A mini-app must declare a permission in `document.permissions` before requesting it; undeclared requests are automatically denied.
/// 2. Grants are persisted per normalized mini-app ID (`agui.miniapp.<appId>.permission.<type>`). Granting Mini-App A never grants Mini-App B.
/// 3. Effective authorization is `authorized` only when BOTH the mini-app grant AND OS authorization are `authorized`.
/// 4. Revoking a mini-app's permission immediately stops its location subscriptions and redacts live location state.
@Observable
public final class AGUIPermissionManager {
    public static let shared = AGUIPermissionManager()

    public private(set) var revision: Int = 0
    public private(set) var pendingPrompt: AGUIPermissionPromptRequest?
    public private(set) var latestLocation: AGUILocationSample?

    @ObservationIgnored public let locationProvider: any AGUILocationProviding
    @ObservationIgnored private let userDefaults: UserDefaults
    @ObservationIgnored private var pendingPromptCompletion: ((AGUIPermissionStatus) -> Void)?
    @ObservationIgnored private var pendingOSCompletions: [((AGUIPermissionStatus) -> Void)] = []
    @ObservationIgnored private var pendingSingleLocationCallbacks: [(appId: String, onSuccess: (AGUILocationSample) -> Void, onError: (String) -> Void)] = []
    @ObservationIgnored private var locationSubscribers: [UUID: String] = [:]
    @ObservationIgnored private var observers: [UUID: () -> Void] = [:]

    public init(
        locationProvider: any AGUILocationProviding = AGUICoreLocationProvider(),
        userDefaults: UserDefaults = .standard
    ) {
        self.locationProvider = locationProvider
        self.userDefaults = userDefaults
        self.latestLocation = locationProvider.lastLocation

        locationProvider.onAuthorizationChange = { [weak self] status in
            self?.handleOSAuthorizationChange(status)
        }
        locationProvider.onLocationUpdate = { [weak self] sample in
            self?.handleLocationSample(sample)
        }
        locationProvider.onLocationError = { [weak self] message in
            self?.handleLocationError(message)
        }
    }

    /// Strips any `#screenId` suffix from embedded screen document IDs so all screens
    /// within one mini-app share the same permission scope.
    public static func normalizeAppId(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let hashIndex = trimmed.firstIndex(of: "#") {
            return String(trimmed[..<hashIndex])
        }
        return trimmed
    }

    public static func storageKey(appId: String, permission: AGUIPermissionType) -> String {
        "agui.miniapp.\(normalizeAppId(appId)).permission.\(permission.rawValue)"
    }

    public var osLocationStatus: AGUIPermissionStatus {
        locationProvider.osAuthorizationStatus
    }

    public func miniAppGrant(for permission: AGUIPermissionType, appId: String) -> AGUIPermissionStatus {
        let normalized = Self.normalizeAppId(appId)
        guard !normalized.isEmpty else { return .denied }
        guard let raw = userDefaults.string(forKey: Self.storageKey(appId: normalized, permission: permission)),
              let parsed = AGUIPermissionStatus(rawValue: raw) else {
            return .notDetermined
        }
        return parsed
    }

    public func effectiveStatus(
        for permission: AGUIPermissionType,
        appId: String,
        declaredPermissions: [AGUIPermissionDeclaration]
    ) -> AGUIPermissionStatus {
        let isDeclared = declaredPermissions.contains { $0.type == permission }
        guard isDeclared else { return .denied }

        let grant = miniAppGrant(for: permission, appId: appId)
        switch grant {
        case .denied, .restricted:
            return grant
        case .notDetermined:
            return .notDetermined
        case .authorized:
            return osAuthorizationStatus(for: permission)
        }
    }

    public func isAuthorized(
        _ permission: AGUIPermissionType,
        appId: String,
        declaredPermissions: [AGUIPermissionDeclaration]
    ) -> Bool {
        effectiveStatus(for: permission, appId: appId, declaredPermissions: declaredPermissions) == .authorized
    }

    /// Requests a permission for a specific mini-app, showing an in-app mini-app consent prompt first
    /// and only escalating to OS authorization if the user allows this mini-app.
    public func requestPermission(
        _ permission: AGUIPermissionType,
        appId: String,
        appTitle: String,
        declaredPermissions: [AGUIPermissionDeclaration],
        completion: @escaping (AGUIPermissionStatus) -> Void
    ) {
        let normalized = Self.normalizeAppId(appId)
        guard let declaration = declaredPermissions.first(where: { $0.type == permission }), !normalized.isEmpty else {
            completion(.denied)
            return
        }

        let currentGrant = miniAppGrant(for: permission, appId: normalized)
        switch currentGrant {
        case .denied, .restricted:
            completion(currentGrant)

        case .authorized:
            ensureOSAuthorization(for: permission, completion: completion)

        case .notDetermined:
            // Cancel any stale pending prompt before presenting the new one
            if let prior = pendingPromptCompletion {
                pendingPromptCompletion = nil
                prior(.denied)
            }
            pendingPrompt = AGUIPermissionPromptRequest(
                appId: normalized,
                appTitle: appTitle,
                permission: permission,
                purpose: declaration.purpose
            )
            pendingPromptCompletion = completion
            bumpRevision()
        }
    }

    /// Called by the host UI when the user taps Allow or Don't Allow on `pendingPrompt`.
    public func resolvePendingPrompt(allow: Bool) {
        guard let prompt = pendingPrompt else { return }
        let completion = pendingPromptCompletion
        pendingPrompt = nil
        pendingPromptCompletion = nil

        let nextGrant: AGUIPermissionStatus = allow ? .authorized : .denied
        setMiniAppGrant(nextGrant, for: prompt.permission, appId: prompt.appId)

        if allow {
            ensureOSAuthorization(for: prompt.permission) { status in
                completion?(status)
            }
        } else {
            completion?(.denied)
        }
    }

    /// Programmatically sets a mini-app's grant (useful for host settings UI and unit tests).
    public func setMiniAppGrant(_ status: AGUIPermissionStatus, for permission: AGUIPermissionType, appId: String) {
        let normalized = Self.normalizeAppId(appId)
        guard !normalized.isEmpty else { return }
        let key = Self.storageKey(appId: normalized, permission: permission)
        if status == .notDetermined {
            userDefaults.removeObject(forKey: key)
        } else {
            userDefaults.set(status.rawValue, forKey: key)
        }
        if status != .authorized && permission == .locationWhenInUse {
            removeLocationSubscribers(for: normalized)
        }
        bumpRevision()
    }

    /// Revokes a single permission for a mini-app (resets to `.notDetermined` so it must re-request consent).
    public func revokePermission(_ permission: AGUIPermissionType, appId: String) {
        setMiniAppGrant(.notDetermined, for: permission, appId: appId)
    }

    /// Resets all declared permissions for a specific mini-app without affecting any other mini-app.
    public func resetPermissions(for appId: String) {
        let normalized = Self.normalizeAppId(appId)
        guard !normalized.isEmpty else { return }
        for permission in AGUIPermissionType.allCases {
            userDefaults.removeObject(forKey: Self.storageKey(appId: normalized, permission: permission))
        }
        removeLocationSubscribers(for: normalized)
        bumpRevision()
    }

    /// Subscribes an authorized screen to continuous location updates. Returns a token to pass to `unsubscribeLocationUpdates`.
    @discardableResult
    public func subscribeLocationUpdates(
        appId: String,
        declaredPermissions: [AGUIPermissionDeclaration]
    ) -> UUID? {
        let normalized = Self.normalizeAppId(appId)
        guard isAuthorized(.locationWhenInUse, appId: normalized, declaredPermissions: declaredPermissions) else {
            return nil
        }
        let token = UUID()
        let wasEmpty = locationSubscribers.isEmpty
        locationSubscribers[token] = normalized
        if wasEmpty {
            locationProvider.startUpdatingLocation()
        }
        return token
    }

    public func unsubscribeLocationUpdates(token: UUID) {
        guard locationSubscribers.removeValue(forKey: token) != nil else { return }
        if locationSubscribers.isEmpty {
            locationProvider.stopUpdatingLocation()
        }
    }

    /// Requests a one-shot location reading if the mini-app is authorized.
    public func fetchCurrentLocation(
        appId: String,
        declaredPermissions: [AGUIPermissionDeclaration],
        onSuccess: @escaping (AGUILocationSample) -> Void,
        onError: @escaping (String) -> Void
    ) {
        let normalized = Self.normalizeAppId(appId)
        guard isAuthorized(.locationWhenInUse, appId: normalized, declaredPermissions: declaredPermissions) else {
            onError("Location permission is not authorized for this mini-app.")
            return
        }
        if let cached = latestLocation ?? locationProvider.lastLocation {
            onSuccess(cached)
            locationProvider.requestSingleLocation()
            return
        }
        pendingSingleLocationCallbacks.append((appId: normalized, onSuccess: onSuccess, onError: onError))
        locationProvider.requestSingleLocation()
    }

    /// Builds the structured `$location` state dictionary for a specific mini-app,
    /// redacting coordinates whenever the mini-app is not authorized.
    public func locationStateValue(
        appId: String,
        declaredPermissions: [AGUIPermissionDeclaration]
    ) -> AGUIValue {
        let normalized = Self.normalizeAppId(appId)
        let miniGrant = miniAppGrant(for: .locationWhenInUse, appId: normalized)
        let osStatus = locationProvider.osAuthorizationStatus
        let effective = effectiveStatus(
            for: .locationWhenInUse,
            appId: normalized,
            declaredPermissions: declaredPermissions
        )

        var dict: [String: AGUIValue] = [
            "status": .string(effective.rawValue),
            "authorized": .bool(effective == .authorized),
            "miniAppStatus": .string(miniGrant.rawValue),
            "osStatus": .string(osStatus.rawValue),
            "latitude": .null,
            "longitude": .null,
            "accuracy": .null,
            "heading": .null,
            "timestamp": .null
        ]

        if effective == .authorized, let sample = latestLocation ?? locationProvider.lastLocation {
            for (k, v) in sample.aguiObject {
                dict[k] = v
            }
        }
        return .object(dict)
    }

    @discardableResult
    public func addObserver(_ handler: @escaping () -> Void) -> UUID {
        let id = UUID()
        observers[id] = handler
        return id
    }

    public func removeObserver(_ id: UUID) {
        observers.removeValue(forKey: id)
    }

    // MARK: - Private Helpers

    private func osAuthorizationStatus(for permission: AGUIPermissionType) -> AGUIPermissionStatus {
        switch permission {
        case .locationWhenInUse:
            return locationProvider.osAuthorizationStatus
        }
    }

    private func ensureOSAuthorization(
        for permission: AGUIPermissionType,
        completion: @escaping (AGUIPermissionStatus) -> Void
    ) {
        let osStatus = osAuthorizationStatus(for: permission)
        if osStatus == .notDetermined {
            pendingOSCompletions.append(completion)
            locationProvider.requestOSAuthorization()
        } else {
            completion(osStatus)
        }
    }

    private func handleOSAuthorizationChange(_ status: AGUIPermissionStatus) {
        if status != .notDetermined, !pendingOSCompletions.isEmpty {
            let completions = pendingOSCompletions
            pendingOSCompletions.removeAll()
            for completion in completions {
                completion(status)
            }
        }
        if status != .authorized && !locationSubscribers.isEmpty {
            locationSubscribers.removeAll()
            locationProvider.stopUpdatingLocation()
        }
        bumpRevision()
    }

    private func handleLocationSample(_ sample: AGUILocationSample) {
        latestLocation = sample
        if !pendingSingleLocationCallbacks.isEmpty {
            let callbacks = pendingSingleLocationCallbacks
            pendingSingleLocationCallbacks.removeAll()
            for entry in callbacks {
                entry.onSuccess(sample)
            }
        }
        bumpRevision()
    }

    private func handleLocationError(_ message: String) {
        if !pendingSingleLocationCallbacks.isEmpty {
            let callbacks = pendingSingleLocationCallbacks
            pendingSingleLocationCallbacks.removeAll()
            for entry in callbacks {
                entry.onError(message)
            }
        }
        bumpRevision()
    }

    private func removeLocationSubscribers(for normalizedAppId: String) {
        locationSubscribers = locationSubscribers.filter { $0.value != normalizedAppId }
        pendingSingleLocationCallbacks.removeAll { $0.appId == normalizedAppId }
        if locationSubscribers.isEmpty {
            locationProvider.stopUpdatingLocation()
        }
    }

    private func bumpRevision() {
        revision &+= 1
        let snapshot = Array(observers.values)
        for handler in snapshot {
            handler()
        }
    }
}
