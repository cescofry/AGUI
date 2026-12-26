import XCTest
@testable import AGUI

private final class StubURLOpener: AGUIURLOpening, @unchecked Sendable {
    private let lock = NSLock()
    private var _openedURLs: [URL] = []
    private let handler: @Sendable (URL) -> Bool

    init(handler: @escaping @Sendable (URL) -> Bool = { _ in true }) {
        self.handler = handler
    }

    var openedURLs: [URL] {
        lock.withLock { _openedURLs }
    }

    @MainActor
    func open(_ url: URL) async -> Bool {
        lock.withLock { _openedURLs.append(url) }
        return handler(url)
    }
}

final class AGUIOpenURLActionTests: XCTestCase {
    // MARK: - Model Decoding & Encoding

    func testDecodeAndEncodeOpenUrlActionAndAliases() throws {
        let canonicalJSON = """
        {
          "type": "openUrl",
          "url": "t3-thread://v2/{{threadId}}",
          "fromStateKey": "fallbackStateUrl",
          "fallbackUrl": "https://t3.example.com/threads/{{threadId}}",
          "onSuccess": { "type": "setState", "key": "opened", "value": true },
          "onFailure": [
            { "type": "setState", "key": "opened", "value": false },
            { "type": "toast", "message": "Could not open T3", "style": "error" }
          ]
        }
        """
        let decoded = try JSONDecoder().decode(AGUIAction.self, from: Data(canonicalJSON.utf8))
        guard case .openUrl(let url, let fromStateKey, let fallbackUrl, let onSuccess, let onFailure) = decoded else {
            return XCTFail("Expected .openUrl action")
        }
        XCTAssertEqual(url, "t3-thread://v2/{{threadId}}")
        XCTAssertEqual(fromStateKey, "fallbackStateUrl")
        XCTAssertEqual(fallbackUrl, "https://t3.example.com/threads/{{threadId}}")
        XCTAssertEqual(onSuccess?.count, 1)
        XCTAssertEqual(onFailure?.count, 2)

        // Round-trip encode/decode preserves canonical type "openUrl".
        let encodedData = try JSONEncoder().encode(decoded)
        let encodedObj = try JSONSerialization.jsonObject(with: encodedData) as? [String: Any]
        XCTAssertEqual(encodedObj?["type"] as? String, "openUrl")
        let roundTripped = try JSONDecoder().decode(AGUIAction.self, from: encodedData)
        XCTAssertEqual(roundTripped, decoded)

        // Alias "openURL" + "onError" decodes cleanly into canonical `.openUrl`.
        let aliasJSON = """
        {
          "type": "openURL",
          "fromStateKey": "$app.deepLink",
          "onError": { "type": "setState", "key": "errored", "value": true }
        }
        """
        let aliasDecoded = try JSONDecoder().decode(AGUIAction.self, from: Data(aliasJSON.utf8))
        if case .openUrl(let aliasUrl, let aliasStateKey, let aliasFallback, _, let aliasFailure) = aliasDecoded {
            XCTAssertNil(aliasUrl)
            XCTAssertEqual(aliasStateKey, "$app.deepLink")
            XCTAssertNil(aliasFallback)
            XCTAssertEqual(aliasFailure?.count, 1)
        } else {
            XCTFail("Expected alias openURL to decode as .openUrl")
        }
    }

    // MARK: - URL Validation & Security Guardrails

    func testURLValidatorAllowsSafeSchemesAndRejectsDangerousSchemes() {
        // Allowed standard & custom app schemes.
        let allowed = [
            "https://example.com/docs?q=agui#top",
            "http://localhost:8080/health",
            "t3-thread://v2/7bf55578-1044-4afc-9291-241fa24cbfcb",
            "shortcuts://run-shortcut?name=Morning%20Brief",
            "mailto:hello@example.com?subject=Hello",
            "tel:+15551234567"
        ]
        for raw in allowed {
            switch AGUIURLOpener.validate(raw) {
            case .success(let url):
                XCTAssertEqual(url.absoluteString, raw)
            case .failure(let error):
                XCTFail("Expected '\(raw)' to be allowed, got error: \(error)")
            }
        }

        // Blocked dangerous schemes (including mixed case and surrounding whitespace).
        let blocked: [(String, String)] = [
            ("javascript:alert(1)", "javascript"),
            ("JAVASCRIPT:void(0)", "javascript"),
            ("  JaVaScRiPt:alert('xss')  ", "javascript"),
            ("vbscript:msgbox(1)", "vbscript"),
            ("data:text/html,<script>alert(1)</script>", "data"),
            ("file:///etc/passwd", "file"),
            ("blob:https://example.com/abc", "blob"),
            ("about:blank", "about"),
            ("applewebdata://internal", "applewebdata")
        ]
        for (raw, expectedScheme) in blocked {
            XCTAssertEqual(AGUIURLOpener.validate(raw), .failure(.blockedScheme(expectedScheme)), "Failed for \(raw)")
        }

        // Malformed / smuggled / empty URLs.
        XCTAssertEqual(AGUIURLOpener.validate(""), .failure(.emptyURL))
        XCTAssertEqual(AGUIURLOpener.validate("   \n  "), .failure(.emptyURL))
        for invalid in [
            "not a url",
            "example.com/missing-scheme",
            "https://",
            "http:///no-host",
            "t3-thread:",
            "t3-thread://",
            "mailto:",
            "java\nscript:alert(1)",
            "https://example.com/has space"
        ] {
            if case .success(let url) = AGUIURLOpener.validate(invalid) {
                XCTFail("Expected '\(invalid)' to fail validation, got \(url)")
            }
        }

        // `AGUILinkResolver` shares the same dangerous-scheme guardrails as `openUrl`.
        let store = AGUIStateStore()
        XCTAssertNil(AGUILinkResolver.resolveURL(url: "javascript:alert(1)", artifactId: nil, artifacts: [:], store: store))
        XCTAssertNil(AGUILinkResolver.resolveURL(url: "file:///etc/passwd", artifactId: nil, artifacts: [:], store: store))
        XCTAssertEqual(
            AGUILinkResolver.resolveURL(url: "t3-thread://v2/abc", artifactId: nil, artifacts: [:], store: store)?.absoluteString,
            "t3-thread://v2/abc"
        )
    }

    // MARK: - Client Execution (Interpolation, `fromStateKey`, Scope, Macros)

    @MainActor
    func testOpenUrlInterpolationFromStateKeyScopeAndMacros() async {
        let opener = StubURLOpener()
        let doc = AGUIDocument(
            id: "com.example.hermes",
            title: "Hermes Brain",
            appState: ["workspaceUrl": .string("https://belva.example.com/workspace")],
            actions: [
                "openSelectedThread": [
                    .openUrl(
                        url: "t3-thread://v2/{{$params.threadId}}",
                        onSuccess: [.setState(key: "macroOpened", value: .bool(true))]
                    )
                ]
            ],
            root: AGUINode(kind: .text(text: "Hermes", lineLimit: nil, multilineAlignment: nil))
        )
        let appState = AGUIAppStateStore(document: doc)
        let store = AGUIStateStore(
            initialValues: [
                "threadId": .string("abc-123"),
                "directLink": .string("https://docs.example.com/guide"),
                "openedCount": .int(0),
                "macroOpened": .bool(false)
            ],
            appState: appState
        )
        let context = AGUIActionExecutionContext(
            document: doc,
            urlOpener: opener
        )

        // 1. Template interpolation from screen state + onSuccess callback.
        store.execute(
            .openUrl(
                url: "t3-thread://v2/{{threadId}}",
                onSuccess: [.increment(key: "openedCount", amount: .int(1))]
            ),
            context: context
        )
        for _ in 0..<40 where store["openedCount"] != .int(1) {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(opener.openedURLs.last?.absoluteString, "t3-thread://v2/abc-123")
        XCTAssertEqual(store["openedCount"], .int(1))

        // 2. `fromStateKey` reading local screen state.
        store.execute(.openUrl(url: nil, fromStateKey: "directLink"), context: context)
        for _ in 0..<40 where opener.openedURLs.count < 2 {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(opener.openedURLs.last?.absoluteString, "https://docs.example.com/guide")

        // 3. `fromStateKey` reading shared `$app.*` state.
        store.execute(.openUrl(url: nil, fromStateKey: "$app.workspaceUrl"), context: context)
        for _ in 0..<40 where opener.openedURLs.count < 3 {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(opener.openedURLs.last?.absoluteString, "https://belva.example.com/workspace")

        // 4. Inside a list row `$item` scope.
        var rowContext = context
        rowContext.scope = .item(.object(["deepLink": .string("t3-thread://v2/row-9")]), index: 0)
        store.execute(.openUrl(url: nil, fromStateKey: "$item.deepLink"), context: rowContext)
        for _ in 0..<40 where opener.openedURLs.count < 4 {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(opener.openedURLs.last?.absoluteString, "t3-thread://v2/row-9")

        // 5. Via `invokeAction` named macro.
        store.execute(
            .invokeAction(name: "openSelectedThread", data: AGUINavigationData(staticValues: ["threadId": .string("macro-42")])),
            context: context
        )
        for _ in 0..<40 where store["macroOpened"] != .bool(true) {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(opener.openedURLs.last?.absoluteString, "t3-thread://v2/macro-42")
        XCTAssertEqual(store["macroOpened"], .bool(true))
    }

    // MARK: - Fallback URL, Blocked Schemes & Failure Handling

    @MainActor
    func testOpenUrlFallbackUrlOnFailureAndDefaultErrorToast() async {
        // Primary custom scheme fails (app not installed), HTTPS fallback succeeds.
        let fallbackOpener = StubURLOpener { url in
            url.scheme == "https"
        }
        let store = AGUIStateStore(initialValues: ["status": .string("idle"), "missingLink": .null])
        let nav = AGUINavigationController()
        let context = AGUIActionExecutionContext(navigation: nav, urlOpener: fallbackOpener)

        store.execute(
            .openUrl(
                url: "t3-thread://v2/thread-1",
                fallbackUrl: "https://t3.example.com/threads/thread-1",
                onSuccess: [.setState(key: "status", value: .string("opened"))],
                onFailure: [.setState(key: "status", value: .string("failed"))]
            ),
            context: context
        )
        for _ in 0..<40 where store["status"] != .string("opened") {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(
            fallbackOpener.openedURLs.map(\.absoluteString),
            ["t3-thread://v2/thread-1", "https://t3.example.com/threads/thread-1"]
        )
        XCTAssertNil(nav.activeToast)

        // When both primary and fallback fail and `onFailure` is provided, run `onFailure` (no unsolicited toast).
        let alwaysFailOpener = StubURLOpener { _ in false }
        let failContext = AGUIActionExecutionContext(navigation: nav, urlOpener: alwaysFailOpener)
        store.set("status", to: .string("idle"))
        store.execute(
            .openUrl(
                url: "t3-thread://v2/thread-2",
                fallbackUrl: "otherapp://open",
                onFailure: [.setState(key: "status", value: .string("custom-failed"))]
            ),
            context: failContext
        )
        for _ in 0..<40 where store["status"] != .string("custom-failed") {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(
            alwaysFailOpener.openedURLs.map(\.absoluteString),
            ["t3-thread://v2/thread-2", "otherapp://open"]
        )
        XCTAssertNil(nav.activeToast)

        // When failure occurs with NO `onFailure`, show a default error toast (works in modals too).
        let modalNav = AGUINavigationController(parent: nav)
        let modalContext = AGUIActionExecutionContext(navigation: modalNav, urlOpener: alwaysFailOpener)
        store.execute(.openUrl(url: "t3-thread://v2/missing-app"), context: modalContext)
        for _ in 0..<40 where modalNav.activeToast == nil {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(modalNav.activeToast?.style, .error)
        XCTAssertTrue(modalNav.activeToast?.message.contains("t3-thread://v2/missing-app") == true)

        // Blocked dangerous scheme NEVER invokes opener AND NEVER falls back to `fallbackUrl`.
        let securityOpener = StubURLOpener()
        let securityContext = AGUIActionExecutionContext(navigation: nav, urlOpener: securityOpener)
        store.set("status", to: .string("idle"))
        store.execute(
            .openUrl(
                url: "javascript:alert(1)",
                fallbackUrl: "https://example.com/safe",
                onFailure: [.setState(key: "status", value: .string("blocked"))]
            ),
            context: securityContext
        )
        XCTAssertEqual(store["status"], .string("blocked"))
        XCTAssertTrue(securityOpener.openedURLs.isEmpty)

        // Missing/null `fromStateKey` falls back to `fallbackUrl` when provided.
        store.execute(
            .openUrl(
                url: nil,
                fromStateKey: "missingLink",
                fallbackUrl: "https://example.com/default"
            ),
            context: securityContext
        )
        for _ in 0..<40 where securityOpener.openedURLs.isEmpty {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(securityOpener.openedURLs.map(\.absoluteString), ["https://example.com/default"])
    }

    // MARK: - Server Callback Response Dispatch & Token Isolation

    @MainActor
    func testServerCallbackReturnsOpenUrlActionWithZeroExtraTaps() async {
        let opener = StubURLOpener()
        let secureStore = AGUISecureStore.inMemory()

        let mockNet = AGUIMockServiceNetworkController(
            endpoints: [
                AGUIMockServiceEndpoint(
                    id: "startThread",
                    method: .post,
                    host: "belva.example.local",
                    pathPattern: "/callbacks/start-t3-thread",
                    script: """
                    var body = request.body || {};
                    var topic = (body.payload && body.payload.topic) || "general";
                    var auth = request.headers["Authorization"] || request.headers["authorization"] || "";
                    serverState.seenAuth = auth;
                    return {
                      aguiResponse: "0.4",
                      state: {
                        lastThreadId: "7bf55578",
                        lastThreadTopic: topic
                      },
                      actions: [
                        {
                          type: "openUrl",
                          url: "t3-thread://v2/7bf55578",
                          fallbackUrl: "https://t3.example.com/threads/7bf55578",
                          onSuccess: { type: "setState", key: "handoffComplete", value: true }
                        }
                      ]
                    };
                    """
                )
            ]
        )

        let doc = AGUIDocument(
            id: "com.example.hermes-brain",
            title: "Hermes Brain",
            networkDomains: ["belva.example.local"],
            root: AGUINode(kind: .text(text: "Dashboard", lineLimit: nil, multilineAlignment: nil))
        )
        let guardedNet = AGUIDomainGuardNetworkController.wrapIfNeeded(
            document: doc,
            secureStore: secureStore,
            wrapped: mockNet
        )
        let store = AGUIStateStore(initialValues: [
            "topic": .string("ingestion"),
            "handoffComplete": .bool(false)
        ])
        let nav = AGUINavigationController()
        let context = AGUIActionExecutionContext(
            document: doc,
            navigation: nav,
            networkController: guardedNet,
            secureStore: secureStore,
            urlOpener: opener
        )

        // Store a Keychain bearer token for the backend domain.
        store.execute(.setAuthToken(token: "secret-belva-token", tokenKey: nil), context: context)

        // Fire callback ("Start New T3 Thread") -> backend returns `AGUIServerResponse` with `openUrl`.
        store.execute(
            .callback(
                id: "start-t3",
                event: "t3.thread.start",
                endpoint: "https://belva.example.local/callbacks/start-t3-thread",
                method: .post,
                headers: nil,
                data: AGUINavigationData(fromStateKeys: ["topic"]),
                includeAppState: nil,
                loadingKey: "isStarting",
                errorKey: "startError",
                cancelPrevious: true,
                onSuccess: nil,
                onError: nil
            ),
            context: context
        )

        for _ in 0..<40 where store["handoffComplete"] != .bool(true) {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }

        // Backend received bearer token on allowlisted domain.
        XCTAssertEqual(mockNet.currentServerState["seenAuth"], .string("Bearer secret-belva-token"))
        // State delta applied before action ran.
        XCTAssertEqual(store["lastThreadId"], .string("7bf55578"))
        XCTAssertEqual(store["lastThreadTopic"], .string("ingestion"))
        XCTAssertEqual(store["isStarting"], .bool(false))
        XCTAssertEqual(store["handoffComplete"], .bool(true))
        // `openUrl` handed off custom scheme directly (not blocked by `networkDomains`, zero token leak).
        XCTAssertEqual(opener.openedURLs.map(\.absoluteString), ["t3-thread://v2/7bf55578"])
        XCTAssertFalse(opener.openedURLs[0].absoluteString.contains("secret-belva-token"))
    }
}
