import Foundation

extension AGUIStateStore {
    // MARK: - Per-Mini-App Permissions & Location

    func attachPermissionObserver(for context: AGUIActionExecutionContext) {
        let manager = context.permissionManager ?? observedPermissionManager
        guard let manager else { return }
        if observedPermissionManager === manager, permissionObserverID != nil {
            return
        }
        if let existingID = permissionObserverID {
            observedPermissionManager?.removeObserver(existingID)
        }
        observedPermissionManager = manager
        permissionObserverID = manager.addObserver { [weak self] in
            guard let self else { return }
            self.syncLocationState(context: self.activeContext, notifyBindings: true)
        }
    }

    func syncLocationState(context: AGUIActionExecutionContext, notifyBindings: Bool) {
        guard let manager = context.permissionManager ?? observedPermissionManager,
              let document = context.document else {
            return
        }
        let nextLocation = manager.locationStateValue(
            appId: document.id,
            declaredPermissions: document.permissions
        )
        var changed: Set<String> = []
        if values["$location"] != nextLocation {
            values["$location"] = nextLocation
            changed.insert("$location")
        }
        if let targetKey = locationTargetKey, !targetKey.isEmpty {
            if nextLocation.value(atPath: "authorized")?.boolValue == true,
               nextLocation.value(atPath: "latitude")?.doubleValue != nil {
                if Self.appStateKey(from: targetKey) != nil {
                    set(targetKey, to: nextLocation)
                } else if values[targetKey] != nextLocation {
                    values[targetKey] = nextLocation
                    changed.insert(targetKey)
                }
            }
        }
        if notifyBindings && !changed.isEmpty {
            notifyStateChanged(changed)
        }
    }

    func executeRequestPermission(
        permission: AGUIPermissionType,
        statusKey: String?,
        onGranted: [AGUIAction]?,
        onDenied: [AGUIAction]?,
        context: AGUIActionExecutionContext
    ) {
        let manager = context.permissionManager ?? observedPermissionManager ?? AGUIPermissionManager.shared
        attachPermissionObserver(for: AGUIActionExecutionContext(
            document: context.document,
            sourceURL: context.sourceURL,
            registry: context.registry,
            navigation: context.navigation,
            networkController: context.networkController,
            permissionManager: manager,
            activationInput: context.activationInput,
            scope: context.scope
        ))

        guard let document = context.document else {
            if let statusKey, !statusKey.isEmpty {
                set(statusKey, to: .string(AGUIPermissionStatus.denied.rawValue))
            }
            if let onDenied, !onDenied.isEmpty {
                execute(onDenied, context: context)
            }
            return
        }

        manager.requestPermission(
            permission,
            appId: document.id,
            appTitle: document.title,
            declaredPermissions: document.permissions
        ) { [weak self] status in
            guard let self else { return }
            self.syncLocationState(context: context, notifyBindings: true)
            if let statusKey, !statusKey.isEmpty {
                self.set(statusKey, to: .string(status.rawValue))
            }
            if status == .authorized {
                if let onGranted, !onGranted.isEmpty {
                    self.execute(onGranted, context: context)
                }
            } else {
                if let onDenied, !onDenied.isEmpty {
                    self.execute(onDenied, context: context)
                }
            }
        }
    }

    func executeStartLocationUpdates(targetKey: String?, context: AGUIActionExecutionContext) {
        guard let document = context.document else { return }
        let manager = context.permissionManager ?? observedPermissionManager ?? AGUIPermissionManager.shared
        stopLocationUpdatesInternal()
        locationTargetKey = targetKey
        attachPermissionObserver(for: AGUIActionExecutionContext(
            document: document,
            sourceURL: context.sourceURL,
            registry: context.registry,
            navigation: context.navigation,
            networkController: context.networkController,
            permissionManager: manager,
            activationInput: context.activationInput,
            scope: context.scope
        ))
        locationSubscriptionToken = manager.subscribeLocationUpdates(
            appId: document.id,
            declaredPermissions: document.permissions
        )
        syncLocationState(context: context, notifyBindings: true)
    }

    func executeFetchCurrentLocation(
        targetKey: String?,
        onSuccess: [AGUIAction]?,
        onError: [AGUIAction]?,
        context: AGUIActionExecutionContext
    ) {
        guard let document = context.document else {
            if let onError, !onError.isEmpty {
                execute(onError, context: context)
            }
            return
        }
        let manager = context.permissionManager ?? observedPermissionManager ?? AGUIPermissionManager.shared
        manager.fetchCurrentLocation(
            appId: document.id,
            declaredPermissions: document.permissions,
            onSuccess: { [weak self] sample in
                guard let self else { return }
                self.syncLocationState(context: context, notifyBindings: true)
                if let targetKey, !targetKey.isEmpty {
                    self.set(targetKey, to: .object(sample.aguiObject))
                }
                if let onSuccess, !onSuccess.isEmpty {
                    self.execute(onSuccess, context: context)
                }
            },
            onError: { [weak self] _ in
                guard let self else { return }
                self.syncLocationState(context: context, notifyBindings: true)
                if let onError, !onError.isEmpty {
                    self.execute(onError, context: context)
                }
            }
        )
    }

    func stopLocationUpdatesInternal() {
        if let token = locationSubscriptionToken {
            observedPermissionManager?.unsubscribeLocationUpdates(token: token)
            locationSubscriptionToken = nil
        }
        locationTargetKey = nil
    }
}
