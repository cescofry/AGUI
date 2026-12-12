import Foundation
import Observation

/// Mini-app-scoped shared observable state container exposed as `$app` across all screens
/// within a single `AGUINavigationContainer`, with optional `UserDefaults` persistence
/// strictly namespaced per mini-app `appId`.
@Observable
public final class AGUIAppStateStore {
    public let appId: String
    public let persistedKeys: Set<String>
    public private(set) var values: [String: AGUIValue]

    @ObservationIgnored private let initialValues: [String: AGUIValue]
    @ObservationIgnored private let userDefaults: UserDefaults
    @ObservationIgnored private var observers: [UUID: (Set<String>) -> Void] = [:]

    public init(
        appId: String = "",
        initialValues: [String: AGUIValue] = [:],
        persistedKeys: [String] = [],
        userDefaults: UserDefaults = .standard
    ) {
        self.appId = appId
        self.initialValues = initialValues
        self.persistedKeys = Set(persistedKeys)
        self.userDefaults = userDefaults

        var hydrated = initialValues
        if !appId.isEmpty {
            for key in self.persistedKeys {
                if let stored = Self.loadPersistedValue(appId: appId, key: key, from: userDefaults) {
                    hydrated[key] = stored
                }
            }
        }
        self.values = hydrated
    }

    public convenience init(document: AGUIDocument, userDefaults: UserDefaults = .standard) {
        self.init(
            appId: document.id,
            initialValues: document.appState,
            persistedKeys: document.persistedAppStateKeys,
            userDefaults: userDefaults
        )
    }

    public static func storageKey(appId: String, key: String) -> String {
        "agui.miniapp.\(appId).state.\(key)"
    }

    public subscript(key: String) -> AGUIValue? {
        get { values[key] }
        set {
            if let newValue {
                set(key, to: newValue)
            } else {
                remove(key)
            }
        }
    }

    public func set(_ key: String, to value: AGUIValue) {
        guard !key.isEmpty, values[key] != value else { return }
        values[key] = value
        persistIfNeeded(key: key, value: value)
        notifyObservers([key])
    }

    public func merge(_ updates: [String: AGUIValue]) {
        var changed: Set<String> = []
        for (key, value) in updates {
            guard !key.isEmpty else { continue }
            if values[key] != value {
                values[key] = value
                persistIfNeeded(key: key, value: value)
                changed.insert(key)
            }
        }
        if !changed.isEmpty {
            notifyObservers(changed)
        }
    }

    public func remove(_ key: String) {
        guard !key.isEmpty else { return }
        let removed = values.removeValue(forKey: key) != nil
        removePersistedIfNeeded(key: key)
        if removed {
            notifyObservers([key])
        }
    }

    public func increment(_ key: String, by amount: AGUIValue? = nil) {
        let delta = amount ?? .int(1)
        let newValue: AGUIValue
        switch (values[key], delta) {
        case (.int(let current), .int(let step)):
            newValue = .int(current + step)
        case (.none, .int(let step)), (.null, .int(let step)):
            newValue = .int(step)
        case (let current, let step):
            let currentDouble = current?.doubleValue ?? 0
            let stepDouble = step.doubleValue ?? 1
            newValue = .double(currentDouble + stepDouble)
        }
        set(key, to: newValue)
    }

    public func toggle(_ key: String) {
        let current = values[key]?.boolValue ?? false
        set(key, to: .bool(!current))
    }

    public func value(forPath path: String) -> AGUIValue? {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let direct = values[trimmed] {
            return direct
        }

        let segments = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard let rootSegment = segments.first else { return nil }
        guard let rootValue = values[String(rootSegment)] else { return nil }

        let remainder = segments.dropFirst()
        if remainder.isEmpty {
            return rootValue
        }
        return rootValue.value(atPathComponents: remainder)
    }

    public func reset(clearPersisted: Bool = false) {
        var changed = Set(values.keys).union(initialValues.keys)
        if clearPersisted && !appId.isEmpty {
            for key in persistedKeys {
                userDefaults.removeObject(forKey: Self.storageKey(appId: appId, key: key))
                changed.insert(key)
            }
            values = initialValues
        } else {
            var hydrated = initialValues
            if !appId.isEmpty {
                for key in persistedKeys {
                    if let stored = Self.loadPersistedValue(appId: appId, key: key, from: userDefaults) {
                        hydrated[key] = stored
                    }
                }
            }
            values = hydrated
        }
        if !changed.isEmpty {
            notifyObservers(changed)
        }
    }

    @discardableResult
    public func addObserver(_ handler: @escaping (Set<String>) -> Void) -> UUID {
        let id = UUID()
        observers[id] = handler
        return id
    }

    public func removeObserver(_ id: UUID) {
        observers.removeValue(forKey: id)
    }

    // MARK: - Persistence Helpers

    private func notifyObservers(_ changedKeys: Set<String>) {
        let snapshot = Array(observers.values)
        for handler in snapshot {
            handler(changedKeys)
        }
    }

    private func persistIfNeeded(key: String, value: AGUIValue) {
        guard !appId.isEmpty, persistedKeys.contains(key) else { return }
        if let encoded = try? value.jsonData(sortedKeys: true) {
            userDefaults.set(encoded, forKey: Self.storageKey(appId: appId, key: key))
        }
    }

    private func removePersistedIfNeeded(key: String) {
        guard !appId.isEmpty, persistedKeys.contains(key) else { return }
        userDefaults.removeObject(forKey: Self.storageKey(appId: appId, key: key))
    }

    private static func loadPersistedValue(
        appId: String,
        key: String,
        from userDefaults: UserDefaults
    ) -> AGUIValue? {
        guard let data = userDefaults.data(forKey: storageKey(appId: appId, key: key)) else {
            return nil
        }
        return try? JSONDecoder().decode(AGUIValue.self, from: data)
    }
}
