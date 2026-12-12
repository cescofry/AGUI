import XCTest
@testable import AGUI

final class AGUIPhase2NetworkingTests: XCTestCase {
    func testHTTPRequestAndMockServicesCodableRoundTrip() throws {
        let json = """
        {
          "schemaVersion": "0.3",
          "id": "network-phase2",
          "title": "Network Demo",
          "mockServerState": { "counter": 0 },
          "mockServices": [
            {
              "id": "getItems",
              "method": "GET",
              "host": "mock.service.local",
              "pathPattern": "/items/:itemId",
              "delayMs": 15,
              "script": "return { id: request.params.itemId, q: request.query.q || '' };"
            }
          ],
          "root": {
            "type": "vstack",
            "children": [
              {
                "type": "button",
                "label": "Fetch",
                "action": {
                  "type": "httpRequest",
                  "id": "loadItem",
                  "url": "https://mock.service.local/items/{{itemId}}",
                  "method": "GET",
                  "headers": { "X-Client": "AGUI" },
                  "data": { "fromState": ["q"], "static": { "v": 1 } },
                  "encoding": "query",
                  "responseKey": "item",
                  "statusCodeKey": "httpStatus",
                  "loadingKey": "isLoading",
                  "errorKey": "errorText",
                  "cancelPrevious": true,
                  "onSuccess": { "type": "setState", "key": "done", "value": true },
                  "onError": [{ "type": "setState", "key": "done", "value": false }]
                }
              },
              {
                "type": "button",
                "label": "Cancel",
                "action": { "type": "cancelRequest", "id": "loadItem" }
              }
            ]
          }
        }
        """

        let doc = try AGUICoder.decode(json)
        XCTAssertEqual(doc.mockServices.count, 1)
        XCTAssertEqual(doc.mockServices[0].pathPattern, "/items/:itemId")
        XCTAssertEqual(doc.mockServerState["counter"], .int(0))

        let roundTripped = try AGUICoder.decode(try AGUICoder.encode(doc))
        XCTAssertEqual(doc, roundTripped)
    }

    func testMockPathPatternMatching() {
        XCTAssertEqual(
            AGUIMockServiceNetworkController.matchPath("/items/abc-123/status", against: "/items/:itemId/status"),
            ["itemId": "abc-123"]
        )
        XCTAssertEqual(
            AGUIMockServiceNetworkController.matchPath("/places/", against: "/places"),
            [:]
        )
        XCTAssertEqual(
            AGUIMockServiceNetworkController.matchPath("/v1/a/b/c", against: "/v1/**"),
            [:]
        )
        XCTAssertEqual(
            AGUIMockServiceNetworkController.matchPath("/v1/search/places", against: "/v1/*/places"),
            [:]
        )
        XCTAssertNil(
            AGUIMockServiceNetworkController.matchPath("/items/abc/extra", against: "/items/:itemId")
        )
    }

    func testMockServiceRouterStatefulCallsEnvelopeGuardErrorsLoggingAndPassthrough() async throws {
        let fallback = PassthroughStubNetworkController()
        fallback.nextResponse = AGUINetworkResponse(
            data: Data("{\"source\":\"real\"}".utf8),
            statusCode: 200
        )

        let logLock = NSLock()
        var loggedEntries: [AGUINetworkLogEntry] = []

        let endpoints: [AGUIMockServiceEndpoint] = [
            // Plain object with string "status" must NOT be mistaken for an HTTP status envelope
            AGUIMockServiceEndpoint(
                id: "pollJob",
                method: .get,
                host: "mock.app.local",
                pathPattern: "/jobs/:jobId/status",
                delayMs: 5,
                script: """
                const step = (serverState.step || 0) + 1;
                serverState.step = step;
                const phase = step === 1 ? "queued" : (step === 2 ? "running" : "completed");
                return { jobId: request.params.jobId, status: phase, eta: Math.max(0, 3 - step) };
                """
            ),
            // Explicit HTTP envelope with custom status code and serverState override
            AGUIMockServiceEndpoint(
                id: "createJob",
                method: .post,
                host: "mock.app.local",
                pathPattern: "/jobs",
                delayMs: 0,
                script: """
                if (!request.body.name) {
                  return { status: 422, body: { error: "Missing name" } };
                }
                return {
                  status: 201,
                  headers: { "X-Mock": "yes" },
                  body: { jobId: "job-7", name: request.body.name },
                  serverState: { step: 0, lastJob: request.body.name }
                };
                """
            )
        ]

        let router = AGUIMockServiceNetworkController(
            endpoints: endpoints,
            initialState: ["step": .int(0)],
            fallback: fallback,
            eventHandler: { entry in
                logLock.withLock { loggedEntries.append(entry) }
            }
        )

        // 1. Explicit 201 POST creating state
        let createResp = try await router.send(AGUINetworkRequest(
            url: "https://mock.app.local/jobs",
            method: .post,
            parameters: ["name": .string("Dispatch")]
        ))
        XCTAssertEqual(createResp.statusCode, 201)
        XCTAssertEqual(createResp.headers["X-Mock"], "yes")
        XCTAssertEqual(router.currentServerState["lastJob"], .string("Dispatch"))

        // 2. Explicit 422 HTTP error
        do {
            _ = try await router.send(AGUINetworkRequest(
                url: "https://mock.app.local/jobs",
                method: .post,
                parameters: [:]
            ))
            XCTFail("Expected HTTP 422 error")
        } catch let AGUINetworkError.httpError(code, body) {
            XCTAssertEqual(code, 422)
            XCTAssertTrue(body?.contains("Missing name") == true)
        }

        // 3. Multi-poll stateful progression with plain domain object containing string "status"
        let poll1 = try await router.send(AGUINetworkRequest(url: "https://mock.app.local/jobs/job-7/status"))
        let val1 = try JSONDecoder().decode(AGUIValue.self, from: poll1.data)
        XCTAssertEqual(poll1.statusCode, 200)
        XCTAssertEqual(val1.value(atPath: "status"), .string("queued"))
        XCTAssertEqual(val1.value(atPath: "jobId"), .string("job-7"))

        let poll2 = try await router.send(AGUINetworkRequest(url: "https://mock.app.local/jobs/job-7/status"))
        let val2 = try JSONDecoder().decode(AGUIValue.self, from: poll2.data)
        XCTAssertEqual(val2.value(atPath: "status"), .string("running"))

        // 4. Unmatched URL passes straight through to fallback transport
        let realResp = try await router.send(AGUINetworkRequest(url: "https://api.external.example/health"))
        XCTAssertEqual(fallback.capturedURLs.last, "https://api.external.example/health")
        let realVal = try JSONDecoder().decode(AGUIValue.self, from: realResp.data)
        XCTAssertEqual(realVal.value(atPath: "source"), .string("real"))

        let logs = logLock.withLock { loggedEntries }
        XCTAssertEqual(logs.count, 4)
        XCTAssertEqual(logs[0].statusCode, 201)
        XCTAssertEqual(logs[1].statusCode, 422)
        XCTAssertNotNil(logs[1].errorMessage)
    }

    @MainActor
    func testStateStoreHTTPRequestStaleSuppressionDeactivationAndPollingLoop() async throws {
        // Test A: Stale response suppression when slow request #1 finishes after fast request #2
        let endpoints: [AGUIMockServiceEndpoint] = [
            AGUIMockServiceEndpoint(
                id: "search",
                method: .get,
                host: "mock.search.local",
                pathPattern: "/search",
                delayMs: 10,
                script: """
                return { query: request.query.q || "", items: [request.query.q || ""] };
                """
            ),
            AGUIMockServiceEndpoint(
                id: "poll",
                method: .get,
                host: "mock.poll.local",
                pathPattern: "/progress",
                delayMs: 5,
                script: """
                const next = (serverState.tick || 0) + 1;
                serverState.tick = next;
                return { tick: next, state: next >= 3 ? "completed" : "active" };
                """
            )
        ]

        let slowStub = ControlledDelayStubNetworkController()
        let sharedApp = AGUIAppStateStore(appId: "net-test")
        let store = AGUIStateStore(
            initialValues: [
                "query": .string("first"),
                "result": .null,
                "isLoading": .bool(false),
                "errorText": .string(""),
                "successCount": .int(0),
                "pollState": .string("idle"),
                "pollTick": .int(0)
            ],
            appState: sharedApp
        )
        let slowCtx = AGUIActionExecutionContext(networkController: slowStub)

        // Fire slow request #1 (cancelPrevious: false so both run concurrently, testing sequence guard!)
        store.execute(
            .httpRequest(
                id: "liveSearch",
                url: "https://example.com/search?q=first",
                method: .get,
                headers: nil,
                data: nil,
                encoding: nil,
                responseKey: "result",
                statusCodeKey: "status",
                loadingKey: "isLoading",
                errorKey: "errorText",
                cancelPrevious: false,
                onSuccess: [.increment(key: "successCount", amount: .int(1))],
                onError: nil
            ),
            context: slowCtx
        )
        XCTAssertEqual(store["isLoading"], .bool(true))

        // Immediately fire faster request #2 under same ID
        store.execute(
            .httpRequest(
                id: "liveSearch",
                url: "https://example.com/search?q=second",
                method: .get,
                headers: nil,
                data: nil,
                encoding: nil,
                responseKey: "result",
                statusCodeKey: "status",
                loadingKey: "isLoading",
                errorKey: "errorText",
                cancelPrevious: false,
                onSuccess: [.increment(key: "successCount", amount: .int(1))],
                onError: nil
            ),
            context: slowCtx
        )

        // Wait past slow request #1's 120ms delay; "fresh" must remain intact and successCount == 1
        try await Task.sleep(nanoseconds: 220_000_000)
        XCTAssertEqual(store.value(forPath: "result.label"), .string("fresh"))
        XCTAssertEqual(store["isLoading"], .bool(false))
        XCTAssertEqual(store["successCount"], .int(1))

        // Test B: Deactivation cancels in-flight requests cleanly
        store.activate(lifecycle: nil, context: slowCtx)
        store.execute(
            .httpRequest(
                id: "pendingReq",
                url: "https://example.com/slow",
                method: .get,
                headers: nil,
                data: nil,
                encoding: nil,
                responseKey: "result",
                statusCodeKey: nil,
                loadingKey: nil,
                errorKey: nil,
                cancelPrevious: true,
                onSuccess: nil,
                onError: nil
            ),
            context: slowCtx
        )
        XCTAssertTrue(store.activeRequestIDs.contains("pendingReq"))
        store.deactivate(lifecycle: nil, context: slowCtx)
        XCTAssertTrue(store.activeRequestIDs.isEmpty)

        // Test C: Repeating timer + httpRequest polling via mockServices until "completed"
        let mockRouter = AGUIMockServiceNetworkController(endpoints: endpoints)
        let pollBinder = AGUIBinding.javascript(
            id: "watchPoll",
            inputs: ["$app.latestPoll"],
            script: """
            const p = inputs["$app.latestPoll"];
            if (!p) { return; }
            const actions = p.state === "completed" ? [{ type: "cancelTimer", id: "statusPoll" }] : [];
            return { state: { pollState: p.state, pollTick: p.tick }, actions: actions };
            """,
            output: nil
        )
        store.setBindings([pollBinder])
        let pollCtx = AGUIActionExecutionContext(networkController: mockRouter)
        store.activate(
            lifecycle: AGUILifecycle(willActivate: [
                .startTimer(
                    id: "statusPoll",
                    interval: 0.03,
                    repeats: true,
                    actions: [
                        .httpRequest(
                            id: "statusPollReq",
                            url: "https://mock.poll.local/progress",
                            method: .get,
                            headers: nil,
                            data: nil,
                            encoding: nil,
                            responseKey: "$app.latestPoll",
                            statusCodeKey: nil,
                            loadingKey: nil,
                            errorKey: nil,
                            cancelPrevious: true,
                            onSuccess: nil,
                            onError: nil
                        )
                    ]
                )
            ]),
            context: pollCtx
        )

        try await Task.sleep(nanoseconds: 250_000_000)
        XCTAssertEqual(store["pollState"], .string("completed"))
        XCTAssertEqual(store["pollTick"], .int(3))
        XCTAssertFalse(store.activeTimerIDs.contains("statusPoll"))
        store.deactivate(lifecycle: nil, context: pollCtx)
    }

    func testWrapIfNeededReturnsFallbackOrWrapsWithoutDoubleWrapping() {
        let fallback = PassthroughStubNetworkController()
        let plainDoc = AGUIDocument(
            id: "plain",
            title: "Plain",
            root: AGUINode(kind: .text(text: "Hi", lineLimit: nil, multilineAlignment: nil))
        )
        let unwrapped = AGUIMockServiceNetworkController.wrapIfNeeded(document: plainDoc, fallback: fallback)
        XCTAssertTrue(unwrapped as AnyObject === fallback)

        let mockDoc = AGUIDocument(
            id: "mocked",
            title: "Mocked",
            mockServices: [
                AGUIMockServiceEndpoint(pathPattern: "/ping", script: "return { ok: true };")
            ],
            root: AGUINode(kind: .text(text: "Hi", lineLimit: nil, multilineAlignment: nil))
        )
        let wrapped = AGUIMockServiceNetworkController.wrapIfNeeded(document: mockDoc, fallback: fallback)
        XCTAssertTrue(wrapped is AGUIMockServiceNetworkController)

        let wrappedAgain = AGUIMockServiceNetworkController.wrapIfNeeded(document: mockDoc, fallback: wrapped)
        XCTAssertTrue(wrappedAgain as AnyObject === wrapped as AnyObject)
    }
}

private final class PassthroughStubNetworkController: AGUINetworkControlling, @unchecked Sendable {
    private let lock = NSLock()
    var nextResponse = AGUINetworkResponse(data: Data(), statusCode: 200)
    private var _capturedURLs: [String] = []

    var capturedURLs: [String] {
        lock.withLock { _capturedURLs }
    }

    func send(_ request: AGUINetworkRequest) async throws -> AGUINetworkResponse {
        let resp = lock.withLock {
            _capturedURLs.append(request.url)
            return nextResponse
        }
        return resp
    }
}

private final class ControlledDelayStubNetworkController: AGUINetworkControlling, Sendable {
    func send(_ request: AGUINetworkRequest) async throws -> AGUINetworkResponse {
        let delay: UInt64
        let body: String
        if request.url.contains("q=first") {
            delay = 120
            body = "{\"label\":\"stale\"}"
        } else if request.url.contains("q=second") {
            delay = 15
            body = "{\"label\":\"fresh\"}"
        } else {
            delay = 200
            body = "{\"label\":\"shouldNotApply\"}"
        }
        try await Task.sleep(nanoseconds: delay * 1_000_000)
        return AGUINetworkResponse(data: Data(body.utf8), statusCode: 200)
    }
}
