import XCTest
@testable import AGUI

final class AGUICallbacksHydrationAndSecurityTests: XCTestCase {
    // MARK: - Model Decoding & Tri-State Refresh

    func testDecodeServerResponseTriStateRefreshAndNewActions() throws {
        let stopJSON = """
        {
          "aguiResponse": "0.4",
          "state": { "status": "completed" },
          "refresh": null,
          "slots": {
            "stage": {
              "templateRef": "completeTpl",
              "state": { "fare": "$18.50" }
            }
          },
          "actions": [
            { "type": "toast", "message": "Arrived!", "style": "success", "duration": 2.5 },
            { "type": "stopRefresh" }
          ]
        }
        """
        let decodedStop = try JSONDecoder().decode(AGUIServerResponse.self, from: Data(stopJSON.utf8))
        XCTAssertEqual(decodedStop.refresh, .stop)
        XCTAssertEqual(decodedStop.state?["status"], .string("completed"))
        XCTAssertEqual(decodedStop.slots?["stage"]?.templateRef, "completeTpl")
        XCTAssertEqual(decodedStop.actions?.count, 2)

        let unchangedJSON = #"{"state":{"ok":true}}"#
        let decodedUnchanged = try JSONDecoder().decode(AGUIServerResponse.self, from: Data(unchangedJSON.utf8))
        XCTAssertEqual(decodedUnchanged.refresh, .unchanged)

        let setJSON = """
        {
          "refresh": {
            "intervalSeconds": 4,
            "url": "/rides/42/status",
            "method": "GET",
            "stopWhen": "rideDone"
          }
        }
        """
        let decodedSet = try JSONDecoder().decode(AGUIServerResponse.self, from: Data(setJSON.utf8))
        if case .set(let policy) = decodedSet.refresh {
            XCTAssertEqual(policy.interval, 4)
            XCTAssertEqual(policy.endpoint, "/rides/42/status")
            XCTAssertEqual(policy.stopWhen, "rideDone")
        } else {
            XCTFail("Expected .set refresh update")
        }

        // Document-level decoding of networkDomains, refresh, lifecycle.onMount, and node.onRefresh.
        let docJSON = """
        {
          "schemaVersion": "0.4",
          "id": "com.example.orders",
          "title": "Orders",
          "networkDomains": ["api.example.com", "*.run.app"],
          "refresh": { "interval": 10, "endpoint": "https://api.example.com/orders" },
          "lifecycle": {
            "onMount": { "type": "increment", "key": "mounts" },
            "willActivate": { "type": "increment", "key": "activates" }
          },
          "root": {
            "type": "scroll",
            "onRefresh": {
              "type": "callback",
              "event": "orders.reload",
              "endpoint": "https://api.example.com/orders/reload",
              "includeAppState": ["sessionId"]
            },
            "children": [
              { "type": "text", "text": "Orders" }
            ]
          }
        }
        """
        let doc = try AGUICoder.decode(docJSON)
        XCTAssertEqual(doc.networkDomains, ["api.example.com", "*.run.app"])
        XCTAssertEqual(doc.refresh?.interval, 10)
        XCTAssertEqual(doc.lifecycle?.onMount.count, 1)
        XCTAssertEqual(doc.lifecycle?.willActivate.count, 1)
        XCTAssertEqual(doc.root.onRefresh?.count, 1)
    }

    // MARK: - Stateless Callback Validation & Hydration Directives

    @MainActor
    func testCallbackValidationErrorAndSuccessHydrationViaMockService() async throws {
        let cache = AGUIBlockCache(directoryURL: nil)
        let resolver = AGUIBlockResolver(cache: cache)
        // Seed a cached style block and cached screen template so we test both X-AGUI-Cached-Blocks and templateRef.
        let themeRef = AGUIBlockReference(id: "app-theme", kind: .styles, url: "https://api.example.com/blocks/theme.json", version: "v2")
        cache.store(payload: .styles(["cta": AGUIStyle(backgroundColor: "#F5C400")]), rawData: Data("{}".utf8), for: themeRef)

        let detailScreen = AGUIScreen(
            title: "Receipt",
            state: ["driver": .string("Pending")],
            root: AGUINode(kind: .text(text: "{{driver}}", lineLimit: nil, multilineAlignment: nil))
        )
        let detailRef = AGUIBlockReference(id: "receiptTpl", kind: .screen, url: "https://api.example.com/screens/receipt.json", version: "v1")
        cache.store(payload: .screen(detailScreen), rawData: Data("{}".utf8), for: detailRef)

        let mockEndpoints = [
            AGUIMockServiceEndpoint(
                id: "submitOrder",
                method: .post,
                host: "api.example.com",
                pathPattern: "/callbacks/order",
                script: """
                var body = request.body || {};
                var payload = body.payload || {};
                var headers = request.headers || {};
                serverState.lastEvent = body.event || "";
                serverState.lastCachedHeader = headers["X-AGUI-Cached-Blocks"] || headers["x-agui-cached-blocks"] || "";
                serverState.lastAppId = headers["X-AGUI-App-Id"] || headers["x-agui-app-id"] || "";
                serverState.hasIdempotency = Boolean(headers["Idempotency-Key"] || headers["idempotency-key"]);
                serverState.sessionFromAppState = (body.appState && body.appState.sessionId) || "";

                if (!payload.destination || payload.destination.length < 3) {
                  return {
                    aguiResponse: "0.4",
                    state: { destinationError: "Enter a valid destination" },
                    actions: [
                      { type: "toast", message: "Please fix errors", style: "error" }
                    ]
                  };
                }

                return {
                  aguiResponse: "0.4",
                  state: { destinationError: "", driver: "Maya" },
                  appState: { lastOrderId: "ord-101" },
                  slots: {
                    summary: {
                      templateRef: "receiptTpl",
                      state: { driver: "Maya" }
                    }
                  },
                  templateRef: "receiptTpl",
                  presentation: "push"
                };
                """
            )
        ]

        let mockNet = AGUIMockServiceNetworkController(endpoints: mockEndpoints)
        let doc = AGUIDocument(
            id: "com.example.taxi",
            title: "Taxi",
            appState: ["sessionId": .string("sess-abc")],
            styles: ["brandTitle": AGUIStyle(foregroundColor: "#111827")],
            root: AGUINode(kind: .text(text: "Book", lineLimit: nil, multilineAlignment: nil))
        )
        let appState = AGUIAppStateStore(document: doc)
        let store = AGUIStateStore(initialValues: ["destination": .string("NY")], appState: appState)
        let nav = AGUINavigationController()
        let context = AGUIActionExecutionContext(
            document: doc,
            navigation: nav,
            networkController: mockNet,
            blockResolver: resolver
        )

        let submitAction = AGUIAction.callback(
            id: "order",
            event: "order.submit",
            endpoint: "https://api.example.com/callbacks/order",
            method: .post,
            headers: nil,
            data: AGUINavigationData(fromStateKeys: ["destination"]),
            includeAppState: ["sessionId"],
            loadingKey: "isSubmitting",
            errorKey: "submitError",
            cancelPrevious: true,
            onSuccess: nil,
            onError: nil
        )

        // 1. Validation failure: stays on screen, populates inline error + native toast.
        store.execute(submitAction, context: context)
        for _ in 0..<40 where store["destinationError"] == nil {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(store["destinationError"], .string("Enter a valid destination"))
        XCTAssertEqual(store["isSubmitting"], .bool(false))
        XCTAssertEqual(nav.activeToast?.message, "Please fix errors")
        XCTAssertEqual(nav.activeToast?.style, .error)
        XCTAssertTrue(nav.path.isEmpty)
        XCTAssertEqual(mockNet.currentServerState["lastEvent"], .string("order.submit"))
        XCTAssertEqual(mockNet.currentServerState["lastAppId"], .string("com.example.taxi"))
        XCTAssertEqual(mockNet.currentServerState["hasIdempotency"], .bool(true))
        XCTAssertEqual(mockNet.currentServerState["sessionFromAppState"], .string("sess-abc"))
        XCTAssertTrue(mockNet.currentServerState["lastCachedHeader"]?.stringValue?.contains("app-theme@v2") == true)

        // 2. Valid submission: updates $app, updates slotOverrides, and pushes hydrated templateRef inheriting parent styles!
        store.set("destination", to: .string("JFK Airport"))
        store.execute(submitAction, context: context)
        for _ in 0..<40 where nav.path.isEmpty {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(appState["lastOrderId"], .string("ord-101"))
        XCTAssertEqual(store.slotOverrides["summary"]?.templateRef, "receiptTpl")
        XCTAssertEqual(nav.path.count, 1)
        if case .document(let pushedDoc) = nav.path[0].destination {
            XCTAssertEqual(pushedDoc.title, "Receipt")
            XCTAssertEqual(pushedDoc.state["driver"], .string("Maya"))
            XCTAssertEqual(pushedDoc.styles["brandTitle"]?.foregroundColor, "#111827")
        } else {
            XCTFail("Expected hydrated templateRef .document route")
        }
    }

    // MARK: - Payload-Driven Refresh Policy & Auto-Stop

    @MainActor
    func testPayloadDrivenRefreshCadenceAndServerNullStop() async {
        let mockNet = AGUIMockServiceNetworkController(
            endpoints: [
                AGUIMockServiceEndpoint(
                    method: .get,
                    host: "api.example.com",
                    pathPattern: "/rides/status",
                    script: """
                    serverState.ticks = (serverState.ticks || 0) + 1;
                    if (serverState.ticks >= 3) {
                      return {
                        aguiResponse: "0.4",
                        state: { tick: serverState.ticks, arrived: true },
                        refresh: null
                      };
                    }
                    return {
                      aguiResponse: "0.4",
                      state: { tick: serverState.ticks, arrived: false }
                    };
                    """
                )
            ]
        )

        let policy = AGUIRefreshPolicy(
            interval: 0.03,
            endpoint: "https://api.example.com/rides/status",
            method: .get
        )
        let doc = AGUIDocument(
            id: "refresh-test",
            title: "Refresh",
            refresh: policy,
            root: AGUINode(kind: .text(text: "{{tick}}", lineLimit: nil, multilineAlignment: nil))
        )

        let store = AGUIStateStore(initialValues: ["tick": .int(0), "arrived": .bool(false)])
        store.minimumRefreshInterval = 0.02
        let context = AGUIActionExecutionContext(document: doc, networkController: mockNet)

        store.activate(lifecycle: nil, context: context)
        XCTAssertTrue(store.isRefreshingPolicyActive)

        for _ in 0..<80 where store["arrived"] != .bool(true) {
            try? await Task.sleep(nanoseconds: 15_000_000)
        }

        XCTAssertEqual(store["tick"], .int(3))
        XCTAssertEqual(store["arrived"], .bool(true))
        XCTAssertFalse(store.isRefreshingPolicyActive)

        // Verify no further ticks occur after server sent `"refresh": null`.
        try? await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(mockNet.currentServerState["ticks"], .int(3))
    }

    // MARK: - Lifecycle `onMount` vs `willActivate` & Confirm Action

    @MainActor
    func testOnMountRunsOnceWhileWillActivateRunsEveryAppearAndConfirmDispatches() {
        let lifecycle = AGUILifecycle(
            onMount: [.increment(key: "mounts", amount: .int(1))],
            willActivate: [.increment(key: "activates", amount: .int(1))]
        )
        let store = AGUIStateStore(initialValues: ["mounts": .int(0), "activates": .int(0), "deleted": .bool(false)])
        let nav = AGUINavigationController()
        let context = AGUIActionExecutionContext(navigation: nav)

        store.activate(lifecycle: lifecycle, context: context)
        XCTAssertEqual(store["mounts"], .int(1))
        XCTAssertEqual(store["activates"], .int(1))

        store.deactivate(lifecycle: lifecycle, context: context)
        store.activate(lifecycle: lifecycle, context: context)
        XCTAssertEqual(store["mounts"], .int(1))
        XCTAssertEqual(store["activates"], .int(2))

        // Confirm action presents dialog and dispatches onConfirm when triggered.
        store.execute(
            .confirm(
                title: "Cancel Ride?",
                message: "A small fee may apply.",
                confirmLabel: "Cancel Ride",
                cancelLabel: "Keep Ride",
                confirmRole: .destructive,
                onConfirm: [.setState(key: "deleted", value: .bool(true))],
                onCancel: nil
            ),
            context: context
        )

        XCTAssertEqual(nav.activeAlert?.title, "Cancel Ride?")
        XCTAssertEqual(nav.activeAlert?.isConfirmationDialog, true)
        XCTAssertEqual(nav.activeAlert?.buttons.count, 2)
        if let confirmButton = nav.activeAlert?.buttons.first {
            nav.triggerAlertButton(confirmButton)
        }
        XCTAssertNil(nav.activeAlert)
        XCTAssertEqual(store["deleted"], .bool(true))
    }

    // MARK: - Security: `networkDomains` Allowlist & Keychain/SecureStore Isolation

    @MainActor
    func testDomainAllowlistAndSecureAuthTokenIsolation() async throws {
        let secureStore = AGUISecureStore.inMemory()
        let mockNet = AGUIMockServiceNetworkController(
            endpoints: [
                AGUIMockServiceEndpoint(
                    method: .get,
                    host: "taxi-api.us-central1.run.app",
                    pathPattern: "/me",
                    script: """
                    var auth = request.headers["Authorization"] || request.headers["authorization"] || "";
                    return { aguiResponse: "0.4", state: { seenAuth: auth } };
                    """
                )
            ]
        )

        let doc = AGUIDocument(
            id: "com.example.secure-taxi",
            title: "Secure Taxi",
            networkDomains: ["api.example.com", "*.run.app", "localhost:8080"],
            root: AGUINode(kind: .text(text: "Secure", lineLimit: nil, multilineAlignment: nil))
        )
        let guarded = AGUIDomainGuardNetworkController.wrapIfNeeded(
            document: doc,
            secureStore: secureStore,
            wrapped: mockNet
        )

        // Allowlist matching checks.
        XCTAssertTrue(AGUIDomainGuardNetworkController.isAllowed(URL(string: "https://api.example.com/v1")!, allowedDomains: doc.networkDomains))
        XCTAssertTrue(AGUIDomainGuardNetworkController.isAllowed(URL(string: "https://taxi-api.us-central1.run.app/me")!, allowedDomains: doc.networkDomains))
        XCTAssertTrue(AGUIDomainGuardNetworkController.isAllowed(URL(string: "http://localhost:8080/health")!, allowedDomains: doc.networkDomains))
        XCTAssertFalse(AGUIDomainGuardNetworkController.isAllowed(URL(string: "https://evil.com/steal")!, allowedDomains: doc.networkDomains))
        XCTAssertFalse(AGUIDomainGuardNetworkController.isAllowed(URL(string: "https://notrun.app/x")!, allowedDomains: doc.networkDomains))

        // Store bearer token via action — verify isolation & non-leakage into state store.
        let store = AGUIStateStore()
        let context = AGUIActionExecutionContext(
            document: doc,
            networkController: guarded,
            secureStore: secureStore
        )
        store.execute(.setAuthToken(token: "tok-secret-999", tokenKey: nil), context: context)

        XCTAssertEqual(secureStore.token(forAppId: "com.example.secure-taxi#rideFlow"), "tok-secret-999")
        XCTAssertNil(secureStore.token(forAppId: "com.example.other-app"))
        XCTAssertNil(store["$auth"])
        XCTAssertEqual(store.interpolate("{{$auth}}"), "")

        // Allowed domain receives Authorization: Bearer tok-secret-999.
        let response = try await guarded.send(AGUINetworkRequest(url: "https://taxi-api.us-central1.run.app/me"))
        let directive = try JSONDecoder().decode(AGUIServerResponse.self, from: response.data)
        XCTAssertEqual(directive.state?["seenAuth"], .string("Bearer tok-secret-999"))

        // Disallowed domain is blocked before transport.
        do {
            _ = try await guarded.send(AGUINetworkRequest(url: "https://evil.com/exfiltrate"))
            XCTFail("Expected disallowed domain to be blocked")
        } catch let error as AGUINetworkError {
            if case .transportError(let msg) = error {
                XCTAssertTrue(msg.contains("disallowed domain"))
            } else {
                XCTFail("Unexpected error: \(error)")
            }
        }

        // Clearing auth token removes it cleanly.
        store.execute(.clearAuthToken(tokenKey: nil), context: context)
        XCTAssertNil(secureStore.token(forAppId: "com.example.secure-taxi"))

        // `setAuthToken` via JSON `fromStateKey` reads from state store.
        let decodedAction = try JSONDecoder().decode(
            AGUIAction.self,
            from: Data(#"{"type":"setAuthToken","fromStateKey":"loginToken"}"#.utf8)
        )
        store.set("loginToken", to: .string("state-tok-777"))
        store.execute(decodedAction, context: context)
        XCTAssertEqual(secureStore.token(forAppId: "com.example.secure-taxi"), "state-tok-777")
    }

    @MainActor
    func testCallbackResolvesColdImportsBeforeNavigatingToTemplateRef() async throws {
        let mockNet = AGUIMockServiceNetworkController(
            endpoints: [
                AGUIMockServiceEndpoint(
                    method: .post,
                    host: "api.taxi.local",
                    pathPattern: "/callbacks/receipt",
                    script: """
                    return {
                      aguiResponse: "0.4",
                      imports: [
                        { id: "receiptTpl", kind: "screen", url: "https://api.taxi.local/blocks/receipt.json", version: "1" }
                      ],
                      templateRef: "receiptTpl",
                      presentation: "modal",
                      state: { totalText: "$24.50" }
                    };
                    """
                ),
                AGUIMockServiceEndpoint(
                    method: .get,
                    host: "api.taxi.local",
                    pathPattern: "/blocks/receipt.json",
                    script: """
                    return {
                      kind: "screen",
                      id: "receiptTpl",
                      version: "1",
                      screen: {
                        title: "Trip Receipt",
                        state: { totalText: "$0.00" },
                        root: { type: "text", text: "Paid {{totalText}}" }
                      }
                    };
                    """
                )
            ]
        )

        let cache = AGUIBlockCache(directoryURL: nil)
        let resolver = AGUIBlockResolver(cache: cache)
        let nav = AGUINavigationController()
        let doc = AGUIDocument(
            id: "cold-import-app",
            title: "Cold Import",
            root: AGUINode(kind: .text(text: "Home", lineLimit: nil, multilineAlignment: nil))
        )
        let store = AGUIStateStore()
        let context = AGUIActionExecutionContext(
            document: doc,
            navigation: nav,
            networkController: mockNet,
            blockResolver: resolver
        )

        store.execute(
            .callback(
                id: "open-receipt",
                event: "receipt.open",
                endpoint: "https://api.taxi.local/callbacks/receipt",
                method: .post,
                headers: nil,
                data: nil,
                includeAppState: nil,
                loadingKey: nil,
                errorKey: nil,
                cancelPrevious: true,
                onSuccess: nil,
                onError: nil
            ),
            context: context
        )

        // Wait up to 2s for async callback + cold block import + modal navigation.
        for _ in 0..<40 {
            if nav.presentedModal != nil { break }
            try await Task.sleep(nanoseconds: 50_000_000)
        }

        let modal = try XCTUnwrap(nav.presentedModal)
        if case .document(let modalDoc) = modal.destination {
            XCTAssertEqual(modalDoc.title, "Trip Receipt")
            XCTAssertEqual(modalDoc.state["totalText"], .string("$24.50"))
        } else {
            XCTFail("Expected .document modal destination after cold import resolution")
        }
        XCTAssertNotNil(cache.cachedScreen(id: "receiptTpl"))
    }
}
