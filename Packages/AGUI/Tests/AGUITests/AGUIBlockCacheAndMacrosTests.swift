import XCTest
@testable import AGUI

final class AGUIBlockCacheAndMacrosTests: XCTestCase {
    // MARK: - Model Decoding & Merge Precedence

    func testDecodeV04BlocksPrefetchMacrosAndBlockRefRoundTrip() throws {
        let json = """
        {
          "schemaVersion": "0.4",
          "id": "v04-blocks-app",
          "title": "Blocks App",
          "imports": [
            {
              "id": "brand-theme",
              "kind": "styles",
              "url": "https://cdn.example.com/blocks/brand-theme.json",
              "version": "v2",
              "priority": "high"
            }
          ],
          "prefetch": [
            {
              "id": "orderDetail",
              "kind": "screen",
              "url": "https://cdn.example.com/screens/order-detail.json",
              "version": "v1",
              "priority": "normal"
            }
          ],
          "blocks": {
            "badge": {
              "type": "text",
              "text": "{{$props.label}}",
              "style": "badgeText"
            }
          },
          "actions": {
            "bumpCounter": [
              { "type": "increment", "key": "count", "amount": 2 },
              { "type": "setState", "key": "lastAction", "value": "bumped" }
            ],
            "singleMacro": {
              "type": "toggle",
              "key": "flag"
            }
          },
          "styles": {
            "badgeText": { "font": "caption", "fontWeight": "bold" }
          },
          "root": {
            "type": "vstack",
            "children": [
              {
                "type": "blockRef",
                "ref": "badge",
                "props": { "label": "Express" },
                "fallback": { "type": "text", "text": "Fallback" }
              },
              {
                "type": "button",
                "label": "Bump",
                "actions": [
                  { "type": "invokeAction", "name": "bumpCounter" },
                  {
                    "type": "prefetch",
                    "blocks": [
                      { "id": "receipt", "kind": "screen", "url": "https://cdn.example.com/screens/receipt.json" }
                    ]
                  }
                ]
              }
            ]
          }
        }
        """

        let decoded = try AGUICoder.decode(json)
        XCTAssertEqual(decoded.schemaVersion, "0.4")
        XCTAssertEqual(decoded.imports.count, 1)
        XCTAssertEqual(decoded.imports[0].cacheToken, "brand-theme@v2")
        XCTAssertEqual(decoded.prefetch.count, 1)
        XCTAssertEqual(decoded.prefetch[0].id, "orderDetail")
        XCTAssertNotNil(decoded.blocks["badge"])
        XCTAssertEqual(decoded.actions["bumpCounter"]?.count, 2)
        XCTAssertEqual(decoded.actions["singleMacro"]?.count, 1)

        // Encode & re-decode round trip.
        let encoded = try AGUICoder.encode(decoded)
        let roundTripped = try AGUICoder.decode(encoded)
        XCTAssertEqual(roundTripped, decoded)
    }

    func testBlockPayloadDecodingWrappedUnwrappedAndKindMismatch() throws {
        // Wrapped styles
        let wrappedStyles = Data("""
        {
          "blockVersion": "0.4",
          "id": "theme",
          "kind": "styles",
          "styles": {
            "primary": { "backgroundColor": "#F5C400", "cornerRadius": 12 }
          }
        }
        """.utf8)
        let decodedWrapped = try AGUIBlockPayload.decode(from: wrappedStyles, expectedKind: .styles, blockId: "theme")
        if case .styles(let map) = decodedWrapped {
            XCTAssertEqual(map["primary"]?.backgroundColor, "#F5C400")
            XCTAssertEqual(map["primary"]?.cornerRadius, 12)
        } else {
            XCTFail("Expected .styles payload")
        }

        // Unwrapped styles
        let directStyles = Data("""
        { "card": { "padding": 16 } }
        """.utf8)
        let decodedDirect = try AGUIBlockPayload.decode(from: directStyles, expectedKind: .styles, blockId: "direct")
        if case .styles(let map) = decodedDirect {
            XCTAssertEqual(map["card"]?.padding, AGUIPadding(all: 16))
        } else {
            XCTFail("Expected direct .styles payload")
        }

        // Wrapped actions (mixed single & array)
        let wrappedActions = Data("""
        {
          "kind": "actions",
          "actions": {
            "resetAll": { "type": "resetState" },
            "bumpTwice": [
              { "type": "increment", "key": "n" },
              { "type": "increment", "key": "n" }
            ]
          }
        }
        """.utf8)
        let decodedActions = try AGUIBlockPayload.decode(from: wrappedActions, expectedKind: .actions, blockId: "acts")
        if case .actions(let map) = decodedActions {
            XCTAssertEqual(map["resetAll"]?.count, 1)
            XCTAssertEqual(map["bumpTwice"]?.count, 2)
        } else {
            XCTFail("Expected .actions payload")
        }

        // Kind mismatch fails fast
        XCTAssertThrowsError(
            try AGUIBlockPayload.decode(from: wrappedStyles, expectedKind: .screen, blockId: "theme")
        ) { error in
            XCTAssertEqual(error as? AGUIBlockError, .kindMismatch(expected: .screen, actual: .styles))
        }
    }

    func testApplyingResolvedBlocksPreservesLocalOverrides() {
        var resolved = AGUIResolvedBlocks()
        resolved.styles["shared"] = AGUIStyle(foregroundColor: "#111111", cornerRadius: 8)
        resolved.styles["importedOnly"] = AGUIStyle(backgroundColor: "#F5C400")
        resolved.actions["sharedMacro"] = [.setState(key: "from", value: .string("import"))]
        resolved.actions["importedMacro"] = [.toggle(key: "ok")]
        resolved.blocks["card"] = AGUINode(kind: .text(text: "Imported Card", lineLimit: nil, multilineAlignment: nil))

        let doc = AGUIDocument(
            id: "precedence-test",
            title: "Precedence",
            styles: [
                "shared": AGUIStyle(foregroundColor: "#FF0000")
            ],
            actions: [
                "sharedMacro": [.setState(key: "from", value: .string("local"))]
            ],
            root: AGUINode(kind: .text(text: "Root", lineLimit: nil, multilineAlignment: nil))
        )

        let merged = doc.applyingResolvedBlocks(resolved)
        XCTAssertEqual(merged.styles["shared"]?.foregroundColor, "#FF0000")
        XCTAssertEqual(merged.styles["importedOnly"]?.backgroundColor, "#F5C400")
        XCTAssertEqual(merged.actions["sharedMacro"], [.setState(key: "from", value: .string("local"))])
        XCTAssertEqual(merged.actions["importedMacro"], [.toggle(key: "ok")])
        XCTAssertNotNil(merged.blocks["card"])
    }

    // MARK: - Persistent Block Cache & Integrity

    func testDiskPersistenceHeaderTokensAndIntegrityVerification() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("agui-block-cache-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let rawData = Data("""
        { "kind": "styles", "styles": { "hero": { "fontSize": 28 } } }
        """.utf8)
        let digest = AGUIBlockCache.sha256Digest(of: rawData)
        let ref = AGUIBlockReference(
            id: "taxi-theme",
            kind: .styles,
            url: "https://cdn.example.com/taxi-theme.json",
            hash: digest
        )

        try AGUIBlockCache.verifyIntegrity(data: rawData, for: ref)

        let badRef = AGUIBlockReference(
            id: "taxi-theme",
            kind: .styles,
            url: "https://cdn.example.com/taxi-theme.json",
            hash: "sha256:0000000000000000000000000000000000000000000000000000000000000000"
        )
        XCTAssertThrowsError(try AGUIBlockCache.verifyIntegrity(data: rawData, for: badRef)) { error in
            if case AGUIBlockError.integrityMismatch(let blockId, _, _) = error {
                XCTAssertEqual(blockId, "taxi-theme")
            } else {
                XCTFail("Expected integrityMismatch, got \(error)")
            }
        }

        let payload = try AGUIBlockPayload.decode(from: rawData, expectedKind: .styles, blockId: ref.id)
        let cache1 = AGUIBlockCache(directoryURL: tempDir)
        cache1.store(payload: payload, rawData: rawData, for: ref, etag: "\"v3\"")

        XCTAssertEqual(cache1.stats().entryCount, 1)
        XCTAssertEqual(cache1.stats().totalBytes, rawData.count)
        XCTAssertEqual(cache1.cachedBlocksHeaderValue(), "taxi-theme@\(digest)")

        // Reload from disk in a brand-new cache instance.
        let cache2 = AGUIBlockCache(directoryURL: tempDir)
        let reloaded = cache2.cachedPayload(for: ref)
        XCTAssertEqual(reloaded, payload)
        XCTAssertEqual(cache2.stats().hits, 1)
        XCTAssertEqual(cache2.etag(for: ref), "\"v3\"")

        cache2.clearAll()
        XCTAssertEqual(cache2.stats().entryCount, 0)
        XCTAssertNil(cache2.cachedBlocksHeaderValue())
    }

    // MARK: - Resolver: Immutable Hits, 304 Revalidation & In-Flight Deduplication

    func testResolverImmutableCacheHitETag304AndDeduplication() async throws {
        let cache = AGUIBlockCache(directoryURL: nil)
        let resolver = AGUIBlockResolver(cache: cache)
        let stub = AGUIStubBlockNetworkController()

        let stylesBytes = Data("""
        { "kind": "styles", "styles": { "cta": { "backgroundColor": "#111827" } } }
        """.utf8)
        let versionedRef = AGUIBlockReference(
            id: "theme",
            kind: .styles,
            url: "https://cdn.example.com/blocks/theme.json",
            version: "v1"
        )

        stub.register(url: "https://cdn.example.com/blocks/theme.json") { _ in
            try? await Task.sleep(nanoseconds: 30_000_000)
            return AGUINetworkResponse(data: stylesBytes, statusCode: 200, headers: ["ETag": "\"etag-theme-1\""])
        }

        // Concurrent resolves deduplicate into a single HTTP request.
        async let first = resolver.resolve(versionedRef, networkController: stub, policy: .revalidate)
        async let second = resolver.resolve(versionedRef, networkController: stub, policy: .revalidate)
        let (p1, p2) = try await (first, second)
        XCTAssertEqual(p1, p2)
        XCTAssertEqual(stub.requestCount(for: "https://cdn.example.com/blocks/theme.json"), 1)

        // Subsequent resolve of immutable versioned reference hits cache with 0 network calls.
        _ = try await resolver.resolve(versionedRef, networkController: stub, policy: .revalidate)
        XCTAssertEqual(stub.requestCount(for: "https://cdn.example.com/blocks/theme.json"), 1)

        // Unversioned block revalidates via If-None-Match and handles HTTP 304.
        let unversionedURL = "https://cdn.example.com/blocks/live-card.json"
        let nodeBytes = Data("""
        { "kind": "node", "node": { "type": "text", "text": "Live Card {{$props.title}}" } }
        """.utf8)
        let unversionedRef = AGUIBlockReference(
            id: "liveCard",
            kind: .node,
            url: unversionedURL
        )

        stub.register(url: unversionedURL) { request in
            if request.headers["If-None-Match"] == "\"card-etag-1\"" {
                return AGUINetworkResponse(data: Data(), statusCode: 304, headers: ["ETag": "\"card-etag-1\""])
            }
            return AGUINetworkResponse(data: nodeBytes, statusCode: 200, headers: ["ETag": "\"card-etag-1\""])
        }

        let initialNode = try await resolver.resolve(unversionedRef, networkController: stub, policy: .revalidate)
        let revalidatedNode = try await resolver.resolve(unversionedRef, networkController: stub, policy: .revalidate)
        XCTAssertEqual(initialNode, revalidatedNode)
        XCTAssertEqual(stub.requestCount(for: unversionedURL), 2)
        XCTAssertEqual(cache.stats().revalidated304Count, 1)
        XCTAssertNotNil(cache.cachedNode(id: "liveCard"))
    }

    // MARK: - Prefetch Scheduler & Zero-Wait Navigation

    @MainActor
    func testPrefetchWarmsScreenBlockForZeroWaitNavigation() async throws {
        let cache = AGUIBlockCache(directoryURL: nil)
        let resolver = AGUIBlockResolver(cache: cache)
        let stub = AGUIStubBlockNetworkController()

        let detailURL = "https://cdn.example.com/screens/order-detail.json"
        let detailBytes = Data("""
        {
          "kind": "screen",
          "screen": {
            "title": "Order #{{$input.orderId}}",
            "state": { "loaded": true },
            "root": { "type": "text", "text": "Details", "style": "parentThemeStyle" }
          }
        }
        """.utf8)
        stub.register(url: detailURL) { _ in
            AGUINetworkResponse(data: detailBytes, statusCode: 200, headers: [:])
        }

        let prefetchRef = AGUIBlockReference(
            id: "orderDetail",
            kind: .screen,
            url: detailURL,
            version: "v1",
            priority: .high
        )
        let doc = AGUIDocument(
            id: "shop-app",
            title: "Shop",
            styles: [
                "parentThemeStyle": AGUIStyle(foregroundColor: "#111827")
            ],
            prefetch: [prefetchRef],
            root: AGUINode(kind: .text(text: "Home", lineLimit: nil, multilineAlignment: nil))
        )

        let store = AGUIStateStore(initialValues: ["orderId": .string("42")])
        let nav = AGUINavigationController()
        let context = AGUIActionExecutionContext(
            document: doc,
            navigation: nav,
            networkController: stub,
            blockResolver: resolver
        )

        // Trigger prefetch action and await background warming.
        store.execute(.prefetch(blocks: doc.prefetch), context: context)
        await store.waitForPrefetches()
        XCTAssertEqual(stub.requestCount(for: detailURL), 1)
        XCTAssertNotNil(cache.cachedScreen(id: "orderDetail"))

        // Navigating to `screenId: "orderDetail"` resolves at 0ms directly from AGUIBlockCache
        // and inherits parent document styles without hitting the network again.
        store.execute(
            .navigate(
                presentation: .push,
                destination: .screen(screenId: "orderDetail", title: nil),
                data: AGUINavigationData(fromStateKeys: ["orderId"])
            ),
            context: context
        )

        XCTAssertEqual(nav.path.count, 1)
        if case .document(let pushedDoc) = nav.path[0].destination {
            XCTAssertEqual(pushedDoc.id, "shop-app#orderDetail")
            XCTAssertEqual(pushedDoc.styles["parentThemeStyle"]?.foregroundColor, "#111827")
            XCTAssertEqual(nav.path[0].input["orderId"], .string("42"))
        } else {
            XCTFail("Expected pre-cached .document route, got \(String(describing: nav.path.first?.destination))")
        }

        // Scheduling the same prefetch again skips the network because the block is already warm.
        store.schedulePrefetch([prefetchRef], context: context)
        await store.waitForPrefetches()
        XCTAssertEqual(stub.requestCount(for: detailURL), 1)
    }

    @MainActor
    func testResolveAllPartialErrorsSyncCacheAndDeactivateCancelsDelayedPrefetch() async {
        let cache = AGUIBlockCache(directoryURL: nil)
        let resolver = AGUIBlockResolver(cache: cache)
        let stub = AGUIStubBlockNetworkController()

        let goodURL = "https://cdn.example.com/blocks/good-styles.json"
        let badURL = "https://cdn.example.com/blocks/missing.json"
        let delayedURL = "https://cdn.example.com/screens/slow-screen.json"

        stub.register(url: goodURL) { _ in
            AGUINetworkResponse(
                data: Data(#"{ "kind": "styles", "styles": { "accent": { "foregroundColor": "#2563EB" } } }"#.utf8),
                statusCode: 200,
                headers: [:]
            )
        }
        stub.register(url: delayedURL) { _ in
            AGUINetworkResponse(
                data: Data(#"{ "kind": "screen", "screen": { "title": "Slow", "root": { "type": "text", "text": "Slow" } } }"#.utf8),
                statusCode: 200,
                headers: [:]
            )
        }

        let goodRef = AGUIBlockReference(id: "good", kind: .styles, url: goodURL, version: "v1")
        let badRef = AGUIBlockReference(id: "missing", kind: .styles, url: badURL, version: "v1")

        let batch = await resolver.resolveAll([goodRef, badRef], networkController: stub, policy: .cacheFirst)
        XCTAssertEqual(batch.resolved.styles["accent"]?.foregroundColor, "#2563EB")
        XCTAssertNotNil(batch.errors["missing"])

        // Warm block is immediately available via synchronous 0ms lookup.
        let syncResolved = resolver.resolveCachedSynchronously([goodRef, badRef])
        XCTAssertEqual(syncResolved.styles["accent"]?.foregroundColor, "#2563EB")

        // Delayed prefetch cancels cleanly on screen deactivate before hitting the network.
        let slowRef = AGUIBlockReference(id: "slow", kind: .screen, url: delayedURL, version: "v1", priority: .low)
        let store = AGUIStateStore()
        let context = AGUIActionExecutionContext(networkController: stub, blockResolver: resolver)
        store.activate(lifecycle: nil, context: context)
        store.schedulePrefetch([slowRef], context: context, delayNanoseconds: 500_000_000)
        XCTAssertEqual(store.activePrefetchKeys.count, 1)

        store.deactivate(lifecycle: nil, context: context)
        XCTAssertTrue(store.activePrefetchKeys.isEmpty)
        XCTAssertEqual(stub.requestCount(for: delayedURL), 0)
    }

    // MARK: - Action Macros (`invokeAction`) & `X-AGUI-Cached-Blocks` Propagation

    @MainActor
    func testInvokeActionMacroParamsRecursionGuardAndCachedBlocksHeader() async throws {
        let cache = AGUIBlockCache(directoryURL: nil)
        let resolver = AGUIBlockResolver(cache: cache)
        let stub = AGUIStubBlockNetworkController()

        // Seed one cached block so outgoing HTTP requests carry X-AGUI-Cached-Blocks.
        let themeRef = AGUIBlockReference(id: "yellow", kind: .styles, url: "https://cdn.example.com/yellow.json", version: "v3")
        cache.store(
            payload: .styles(["bg": AGUIStyle(backgroundColor: "#F5C400")]),
            rawData: Data("{}".utf8),
            for: themeRef
        )

        let capturedHeader = AGUIValueBox<String?>(nil)
        stub.register(url: "https://api.example.com/trips/trip-77/ping") { request in
            capturedHeader.set(request.headers[AGUIBlockCache.cachedBlocksHeaderName])
            return AGUINetworkResponse(data: Data(#"{"ok":true}"#.utf8), statusCode: 200, headers: [:])
        }

        let doc = AGUIDocument(
            id: "macro-app",
            title: "Macros",
            actions: [
                "pingTrip": [
                    .javascript(
                        id: "recordParam",
                        inputs: ["$params.tripId"],
                        script: "return { state: { lastTrip: inputs['$params.tripId'] } };",
                        output: nil
                    ),
                    .httpRequest(
                        id: "ping",
                        url: "https://api.example.com/trips/{{$params.tripId}}/ping",
                        method: .get,
                        headers: nil,
                        data: nil,
                        encoding: nil,
                        responseKey: "pingResponse",
                        statusCodeKey: "pingStatus",
                        loadingKey: nil,
                        errorKey: nil,
                        cancelPrevious: true,
                        onSuccess: nil,
                        onError: nil
                    )
                ],
                "infiniteLoop": [
                    .increment(key: "loopTicks", amount: .int(1)),
                    .invokeAction(name: "infiniteLoop", data: nil)
                ]
            ],
            root: AGUINode(kind: .text(text: "Macros", lineLimit: nil, multilineAlignment: nil))
        )

        let store = AGUIStateStore(initialValues: ["selectedTrip": .string("trip-77"), "loopTicks": .int(0)])
        let context = AGUIActionExecutionContext(
            document: doc,
            networkController: stub,
            blockResolver: resolver
        )

        store.execute(
            .invokeAction(
                name: "pingTrip",
                data: AGUINavigationData(fromState: ["tripId": "selectedTrip"])
            ),
            context: context
        )

        XCTAssertEqual(store["lastTrip"], .string("trip-77"))

        // Wait briefly for the async httpRequest task inside the macro.
        for _ in 0..<25 where store["pingStatus"] == nil {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertEqual(store["pingStatus"], .int(200))
        XCTAssertEqual(capturedHeader.get(), "yellow@v3")

        // Verify recursion guard terminates infinite macro loops safely.
        store.execute(.invokeAction(name: "infiniteLoop", data: nil), context: context)
        XCTAssertEqual(store["loopTicks"], .int(AGUIStateStore.maxActionMacroDepth))
        XCTAssertTrue(store.javascriptLogs.contains(where: { $0.level == .warn && $0.bindingId == "invokeAction:infiniteLoop" }))
    }
}

// MARK: - Test Helpers

private final class AGUIValueBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T

    init(_ initial: T) {
        self.value = initial
    }

    func get() -> T {
        lock.withLock { value }
    }

    func set(_ newValue: T) {
        lock.withLock { value = newValue }
    }
}

private final class AGUIStubBlockNetworkController: AGUINetworkControlling, @unchecked Sendable {
    typealias Handler = @Sendable (AGUINetworkRequest) async throws -> AGUINetworkResponse

    private let lock = NSLock()
    private var handlers: [String: Handler] = [:]
    private var counts: [String: Int] = [:]

    func register(url: String, handler: @escaping Handler) {
        lock.withLock { handlers[url] = handler }
    }

    func requestCount(for url: String) -> Int {
        lock.withLock { counts[url, default: 0] }
    }

    func send(_ request: AGUINetworkRequest) async throws -> AGUINetworkResponse {
        let key = (try? request.resolvedURL().absoluteString) ?? request.url
        let handler: Handler? = lock.withLock {
            counts[key, default: 0] += 1
            return handlers[key]
        }
        guard let handler else {
            throw AGUINetworkError.httpError(statusCode: 404, responseBody: "No stub registered for \(key)")
        }
        return try await handler(request)
    }
}
