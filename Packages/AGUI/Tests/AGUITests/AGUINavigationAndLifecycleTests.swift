import XCTest
@testable import AGUI

final class AGUINavigationAndLifecycleTests: XCTestCase {
    func testEmbeddedScreensInheritanceAndNavigationRoundTrip() throws {
        let json = """
        {
          "schemaVersion": "0.2",
          "id": "sample-catalog",
          "title": "Sample Catalog",
          "state": { "category": "Audio", "item": "Studio Monitor" },
          "styles": { "banner": { "padding": 12, "backgroundColor": "#FFE082" } },
          "artifacts": {
            "logo": { "kind": "image", "source": { "type": "sfSymbol", "name": "star.fill" } }
          },
          "screens": {
            "details": {
              "title": "Item Details",
              "state": { "secondsLeft": 60, "expired": false },
              "styles": { "localTag": { "font": "caption" } },
              "lifecycle": {
                "willActivate": [
                  {
                    "type": "startTimer",
                    "id": "countdown",
                    "interval": 1.0,
                    "repeats": true,
                    "action": { "type": "increment", "key": "secondsLeft", "amount": -1 }
                  }
                ],
                "willDeactivate": { "type": "cancelTimer", "id": "countdown" }
              },
              "root": {
                "type": "vstack",
                "disabledWhen": "expired",
                "children": [
                  { "type": "text", "text": "{{$input.category}} {{$input.item}}" },
                  { "type": "button", "label": "Done", "action": { "type": "pop" } }
                ]
              }
            }
          },
          "root": {
            "type": "button",
            "label": "Details",
            "action": {
              "type": "navigate",
              "presentation": "push",
              "destination": { "type": "screen", "screenId": "details" },
              "data": { "fromState": ["category", "item"], "static": { "source": "start" } }
            }
          }
        }
        """

        let doc = try AGUICoder.decode(json)
        let detailsDoc = try XCTUnwrap(doc.makeScreenDocument(screenId: "details"))
        XCTAssertEqual(detailsDoc.title, "Item Details")
        XCTAssertNotNil(detailsDoc.styles["banner"])
        XCTAssertNotNil(detailsDoc.styles["localTag"])
        XCTAssertNotNil(detailsDoc.artifacts["logo"])
        XCTAssertEqual(detailsDoc.state["secondsLeft"], .int(60))
        XCTAssertNil(detailsDoc.state["category"])
        XCTAssertEqual(detailsDoc.lifecycle?.willActivate.count, 1)
        XCTAssertEqual(detailsDoc.lifecycle?.willDeactivate.count, 1)

        let roundTripped = try AGUICoder.decode(try AGUICoder.encode(doc))
        XCTAssertEqual(doc, roundTripped)
    }

    func testNavigationControllerPushModalDismissAndCustomActionContext() throws {
        let screen = AGUIScreen(
            title: "Detail Screen",
            state: ["count": .int(0)],
            root: AGUINode(kind: .text(text: "{{$input.brand}}", lineLimit: nil, multilineAlignment: nil))
        )
        let doc = AGUIDocument(
            id: "nav-app",
            title: "Root",
            state: ["brand": .string("Toyota"), "car": .string("Supra")],
            screens: ["details": screen],
            root: AGUINode(kind: .text(text: "Home", lineLimit: nil, multilineAlignment: nil))
        )
        let store = AGUIStateStore(initialValues: doc.state)
        let baseURL = try XCTUnwrap(URL(string: "https://cdn.example.com/apps/index.json"))

        var rootDismissed = false
        let nav = AGUINavigationController(onRootDismiss: { rootDismissed = true })
        let registry = AGUIActionRegistry()
        var customCapturedURL: URL?
        registry.register("hostNavigate") { actionCtx in
            customCapturedURL = actionCtx.sourceURL
            XCTAssertEqual(actionCtx.activationInput["origin"], .string("deeplink"))
            actionCtx.navigation?.pop()
        }

        let ctx = AGUIActionExecutionContext(
            document: doc,
            sourceURL: baseURL,
            registry: registry,
            navigation: nav,
            activationInput: ["origin": .string("deeplink")]
        )

        // Push embedded screen
        store.execute(
            .navigate(
                presentation: .push,
                destination: .screen(screenId: "details"),
                data: AGUINavigationData(fromStateKeys: ["brand", "car"])
            ),
            context: ctx
        )
        XCTAssertEqual(nav.path.count, 1)
        XCTAssertEqual(nav.path.first?.input["brand"], .string("Toyota"))

        // Custom host action receives navigation, sourceURL, and activationInput
        store.execute(.custom(name: "hostNavigate", payload: nil), context: ctx)
        XCTAssertEqual(customCapturedURL, baseURL)
        XCTAssertTrue(nav.path.isEmpty)

        // Push remote payload immediately (relative URL + headers + input)
        store.execute(
            .navigate(
                presentation: .push,
                destination: .remotePayload(
                    url: "screens/thanks.json",
                    method: .post,
                    headers: ["X-Brand": "{{brand}}"],
                    encoding: .jsonBody,
                    title: "Thanks"
                ),
                data: AGUINavigationData(fromStateKeys: ["brand"])
            ),
            context: ctx
        )
        if case .remotePayload(let req) = nav.path.last?.destination {
            XCTAssertEqual(try req.resolvedURL().absoluteString, "https://cdn.example.com/apps/screens/thanks.json")
            XCTAssertEqual(req.method, .post)
            XCTAssertEqual(req.headers["X-Brand"], "Toyota")
            XCTAssertEqual(req.parameters["brand"], .string("Toyota"))
        } else {
            XCTFail("Expected remotePayload route")
        }

        // Present modal webView with interpolated URL + query params
        store.execute(
            .navigate(
                presentation: .modal,
                destination: .webView(url: "https://www.autotrader.com/cars-for-sale/{{brand}}", title: "AutoTrader"),
                data: AGUINavigationData(fromState: ["model": "car"])
            ),
            context: ctx
        )
        if case .webView(let url) = nav.presentedModal?.destination {
            XCTAssertEqual(url.absoluteString, "https://www.autotrader.com/cars-for-sale/Toyota?model=Supra")
        } else {
            XCTFail("Expected webView route")
        }

        let childModalNav = AGUINavigationController(parent: nav)
        childModalNav.dismiss()
        XCTAssertNil(nav.presentedModal)

        store.execute(.popToRoot, context: ctx)
        XCTAssertTrue(nav.path.isEmpty)
        store.execute(.dismiss, context: ctx)
        XCTAssertTrue(rootDismissed)
    }

    @MainActor
    func testLifecycleActivationReActivationAndTimerCleanup() async throws {
        let nav = AGUINavigationController()
        nav.push(AGUINavigationRoute(destination: .error("placeholder")))

        let lifecycle = AGUILifecycle(
            willActivate: [
                .increment(key: "activations", amount: .int(1)),
                .startTimer(
                    id: "tick",
                    interval: 0.03,
                    repeats: true,
                    actions: [.increment(key: "ticks", amount: .int(1))]
                )
            ],
            willDeactivate: [
                .increment(key: "deactivations", amount: .int(1))
            ]
        )

        let store = AGUIStateStore(initialValues: ["activations": .int(0), "deactivations": .int(0), "ticks": .int(0)])
        let ctx = AGUIActionExecutionContext(navigation: nav)

        // Initial activation
        store.activate(input: ["brand": .string("Mazda")], lifecycle: lifecycle, context: ctx)
        XCTAssertEqual(store["activations"], .int(1))
        XCTAssertEqual(store.interpolate("{{$input.brand}}"), "Mazda")
        XCTAssertTrue(store.activeTimerIDs.contains("tick"))

        try await Task.sleep(nanoseconds: 80_000_000)
        let ticksFirstPass = store["ticks"]?.intValue ?? 0
        XCTAssertGreaterThanOrEqual(ticksFirstPass, 1)

        // Deactivate (simulating pushing a child WebView) cancels timers cleanly
        store.deactivate(lifecycle: lifecycle, context: ctx)
        XCTAssertEqual(store["deactivations"], .int(1))
        XCTAssertTrue(store.activeTimerIDs.isEmpty)
        let frozenTicks = store["ticks"]?.intValue ?? 0

        try await Task.sleep(nanoseconds: 70_000_000)
        XCTAssertEqual(store["ticks"]?.intValue, frozenTicks)

        // Re-activate (simulating popping back from WebView) preserves state & resumes timer
        store.activate(input: ["brand": .string("Mazda")], lifecycle: lifecycle, context: ctx)
        XCTAssertEqual(store["activations"], .int(2))
        XCTAssertTrue(store.activeTimerIDs.contains("tick"))

        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertGreaterThan(store["ticks"]?.intValue ?? 0, frozenTicks)
        store.deactivate(lifecycle: lifecycle, context: ctx)
        XCTAssertTrue(store.activeTimerIDs.isEmpty)
    }

    @MainActor
    func testRemotePayloadLoaderSuccessAndFailureTransitions() async throws {
        let mock = AGUIMockNetworkController()
        let loader = AGUIRemotePayloadLoader()
        let request = AGUINetworkRequest(url: "https://mock.agui.local/report-received.json")

        mock.setResult(.failure(AGUINetworkError.httpError(statusCode: 500, responseBody: "Boom")))
        await loader.load(request: request, using: mock)
        if case .failed(let message) = loader.state {
            XCTAssertTrue(message.contains("500"))
        } else {
            XCTFail("Expected failed state")
        }

        let payload = """
        {
          "schemaVersion": "0.2",
          "id": "thanks",
          "title": "Report Received",
          "root": { "type": "text", "text": "Thanks for reporting {{$input.brand}}" }
        }
        """
        mock.setResult(.success(AGUINetworkResponse(
            data: Data(payload.utf8),
            statusCode: 200,
            finalURL: URL(string: "https://mock.agui.local/report-received.json")
        )))
        await loader.load(request: request, using: mock)
        if case .loaded(let doc, let finalURL) = loader.state {
            XCTAssertEqual(doc.id, "thanks")
            XCTAssertEqual(finalURL?.absoluteString, "https://mock.agui.local/report-received.json")
        } else {
            XCTFail("Expected loaded state")
        }
    }
}

private final class AGUIMockNetworkController: AGUINetworkControlling, @unchecked Sendable {
    private let lock = NSLock()
    private var nextResult: Result<AGUINetworkResponse, Error> = .failure(AGUINetworkError.invalidResponse)

    func setResult(_ result: Result<AGUINetworkResponse, Error>) {
        lock.withLock { nextResult = result }
    }

    func send(_ request: AGUINetworkRequest) async throws -> AGUINetworkResponse {
        let result = lock.withLock { nextResult }
        return try result.get()
    }
}
