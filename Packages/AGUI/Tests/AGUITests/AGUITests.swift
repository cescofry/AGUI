import XCTest
@testable import AGUI

final class AGUITests: XCTestCase {
    func testDocumentDecodeAndStyleResolution() throws {
        let json = """
        {
          "schemaVersion": "0.2",
          "id": "demo",
          "title": "Demo",
          "state": { "count": 2, "active": true },
          "styles": {
            "base": { "font": "title", "foregroundColor": "red" },
            "accent": { "foregroundColor": "#112233", "padding": 12 }
          },
          "root": {
            "type": "text",
            "text": "Count: {{count}}",
            "styles": ["base", "accent"],
            "inlineStyle": { "cornerRadius": 8 }
          }
        }
        """

        let document = try AGUICoder.decode(json)
        XCTAssertEqual(document.id, "demo")
        XCTAssertEqual(document.state["count"], .int(2))
        XCTAssertEqual(document.state["active"], .bool(true))

        let resolved = document.resolvedStyle(for: document.root)
        XCTAssertEqual(resolved.font, .title)
        XCTAssertEqual(resolved.foregroundColor, "#112233")
        XCTAssertEqual(resolved.padding, AGUIPadding(all: 12))
        XCTAssertEqual(resolved.cornerRadius, 8)
    }

    func testStateInterpolationAndActions() {
        let store = AGUIStateStore(initialValues: [
            "count": .int(0),
            "enabled": .bool(false),
            "name": .string("AGUI")
        ])

        XCTAssertEqual(store.interpolate("Hello {{name}}: {{count}}"), "Hello AGUI: 0")
        XCTAssertEqual(store.interpolate("Missing {{unknown}}"), "Missing {{unknown}}")

        store.execute(.increment(key: "count", amount: .int(3)))
        store.execute(.toggle(key: "enabled"))
        XCTAssertEqual(store["count"], .int(3))
        XCTAssertEqual(store["enabled"], .bool(true))
        XCTAssertTrue(store.evaluateCondition("enabled"))
        XCTAssertFalse(store.evaluateCondition("!enabled"))

        store.execute(.resetState)
        XCTAssertEqual(store["count"], .int(0))
        XCTAssertEqual(store["enabled"], .bool(false))
    }

    func testUnknownNodeDecodesGracefully() throws {
        let json = """
        {
          "id": "future",
          "title": "Future App",
          "root": {
            "type": "hologramChart",
            "data": [1, 2, 3]
          }
        }
        """
        let document = try AGUICoder.decode(json)
        XCTAssertEqual(document.root.kind, .unknown(type: "hologramChart"))
    }

    func testAllCatalogueViewsAndMapRoundTrip() throws {
        let json = """
        {
          "schemaVersion": "0.2",
          "id": "views-suite",
          "title": "All Views",
          "artifacts": {
            "guide": {
              "kind": "link",
              "source": { "type": "url", "url": "https://example.com/guide" }
            }
          },
          "root": {
            "type": "vstack",
            "children": [
              {
                "type": "toggle",
                "label": "Enabled",
                "bind": "isEnabled",
                "systemImage": "bell",
                "toggleStyle": "switch",
                "disabledWhen": "isLocked"
              },
              {
                "type": "textField",
                "label": "Email",
                "placeholder": "you@example.com",
                "bind": "email",
                "secure": false,
                "keyboardType": "email",
                "autocapitalization": "never",
                "autocorrectionDisabled": true,
                "textFieldStyle": "roundedBorder",
                "submitLabel": "done"
              },
              {
                "type": "textarea",
                "placeholder": "Enter bio",
                "bind": "bio",
                "minHeight": 120,
                "autocorrectionDisabled": false
              },
              {
                "type": "picker",
                "label": "Size",
                "options": [
                  "Small",
                  { "label": "Large", "value": "lg", "systemImage": "arrow.up" }
                ],
                "bind": "size",
                "pickerStyle": "segmented"
              },
              {
                "type": "datePicker",
                "label": "Schedule",
                "bind": "scheduledAt",
                "displayedComponents": ["date", "time"],
                "datePickerStyle": "compact",
                "minDate": "2026-01-01",
                "maxDate": "2026-12-31"
              },
              {
                "type": "slider",
                "label": "Volume",
                "min": 0,
                "max": 100,
                "step": 5,
                "bind": "volume"
              },
              {
                "type": "link",
                "label": "Open Guide",
                "artifactId": "guide",
                "systemImage": "book"
              },
              {
                "type": "map",
                "latitude": 37.3346,
                "longitude": -122.009,
                "latitudeDelta": 0.02,
                "longitudeDelta": 0.02,
                "mapStyle": "hybrid",
                "interactionModes": ["pan", "zoom"],
                "markers": [
                  {
                    "id": "hq",
                    "title": "HQ",
                    "latitude": 37.3346,
                    "longitude": -122.009,
                    "systemImage": "mappin",
                    "tint": "#FF3B30"
                  }
                ]
              }
            ]
          }
        }
        """

        let decoded = try AGUICoder.decode(json)
        guard case .vstack(_, _, let children) = decoded.root.kind else {
            return XCTFail("Expected vstack root")
        }
        XCTAssertEqual(children.count, 8)

        if case .textArea(let placeholder, let bind, let minHeight, let autocorrectionDisabled, _) = children[2].kind {
            XCTAssertEqual(placeholder, "Enter bio")
            XCTAssertEqual(bind, "bio")
            XCTAssertEqual(minHeight, 120)
            XCTAssertEqual(autocorrectionDisabled, false)
        } else {
            XCTFail("Expected textArea node from 'textarea' alias")
        }

        if case .picker(_, let options, let bind, let pickerStyle, _) = children[3].kind {
            XCTAssertEqual(bind, "size")
            XCTAssertEqual(pickerStyle, .segmented)
            XCTAssertEqual(options, [
                AGUIPickerOption(label: "Small", value: "Small"),
                AGUIPickerOption(label: "Large", value: "lg", systemImage: "arrow.up")
            ])
        } else {
            XCTFail("Expected picker node")
        }

        if case .datePicker(_, _, let components, _, _, _, _) = children[4].kind {
            XCTAssertEqual(components, [.date, .hourAndMinute])
        } else {
            XCTFail("Expected datePicker node")
        }

        if case .map(let lat, let lon, _, _, let markers, let mapStyle, let modes) = children[7].kind {
            XCTAssertEqual(lat, 37.3346)
            XCTAssertEqual(lon, -122.009)
            XCTAssertEqual(mapStyle, .hybrid)
            XCTAssertEqual(modes, [.pan, .zoom])
            XCTAssertEqual(markers?.count, 1)
            XCTAssertEqual(markers?.first?.title, "HQ")
        } else {
            XCTFail("Expected map node")
        }

        let encoded = try AGUICoder.encode(decoded)
        let roundTripped = try AGUICoder.decode(encoded)
        XCTAssertEqual(decoded, roundTripped)
    }

    func testTwoWayBindingsAndDateCodec() throws {
        let store = AGUIStateStore(initialValues: [
            "flag": .bool(false),
            "name": .string("Initial"),
            "level": .int(50),
            "day": .string("2026-12-11")
        ])

        let boolBinding = store.boolBinding(for: "flag")
        XCTAssertFalse(boolBinding.wrappedValue)
        boolBinding.wrappedValue = true
        XCTAssertEqual(store["flag"], .bool(true))

        let stringBinding = store.stringBinding(for: "name")
        XCTAssertEqual(stringBinding.wrappedValue, "Initial")
        stringBinding.wrappedValue = "Updated"
        XCTAssertEqual(store["name"], .string("Updated"))

        let clampedBinding = store.doubleBinding(for: "level", clampedTo: 0...100)
        XCTAssertEqual(clampedBinding.wrappedValue, 50)
        clampedBinding.wrappedValue = 150
        XCTAssertEqual(store["level"], .double(100))

        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let parsedDay = try XCTUnwrap(AGUIDateCodec.parse("2026-12-11", timeZone: utc))
        XCTAssertEqual(AGUIDateCodec.format(parsedDay, components: [.date], timeZone: utc), "2026-12-11")

        let parsedISO = try XCTUnwrap(AGUIDateCodec.parse("2026-12-11T09:30:00Z"))
        XCTAssertEqual(AGUIDateCodec.format(parsedISO, components: [.date, .hourAndMinute]), "2026-12-11T09:30:00Z")

        let parsedTime = try XCTUnwrap(AGUIDateCodec.parse("14:45", timeZone: utc))
        XCTAssertEqual(AGUIDateCodec.format(parsedTime, components: [.hourAndMinute], timeZone: utc), "14:45")
    }

    func testLinkResolverHandlesDirectInterpolatedAndArtifactURLs() {
        let store = AGUIStateStore(initialValues: ["slug": .string("swift")])
        let artifacts: [String: AGUIArtifact] = [
            "docs": AGUIArtifact(kind: .link, source: .url(url: "https://example.com/docs"))
        ]

        let direct = AGUILinkResolver.resolveURL(
            url: "https://example.com/{{slug}}",
            artifactId: nil,
            artifacts: artifacts,
            store: store
        )
        XCTAssertEqual(direct?.absoluteString, "https://example.com/swift")

        let fromArtifact = AGUILinkResolver.resolveURL(
            url: nil,
            artifactId: "docs",
            artifacts: artifacts,
            store: store
        )
        XCTAssertEqual(fromArtifact?.absoluteString, "https://example.com/docs")

        let invalid = AGUILinkResolver.resolveURL(
            url: "not a url",
            artifactId: "missing",
            artifacts: artifacts,
            store: store
        )
        XCTAssertNil(invalid)
    }

    func testStructuredAGUIValueCodablePathAndJSONObjectBridging() throws {
        let json = """
        {
          "nullVal": null,
          "boolVal": true,
          "intVal": 1,
          "doubleVal": 2.5,
          "stringVal": "hello",
          "arrayVal": ["Civic", "Accord", { "trim": "Touring" }],
          "objectVal": {
            "brand": "Honda",
            "year": 2026,
            "available": false
          }
        }
        """

        let decoded = try JSONDecoder().decode(AGUIValue.self, from: Data(json.utf8))
        XCTAssertEqual(decoded.value(atPath: "nullVal"), .null)
        XCTAssertEqual(decoded.value(atPath: "boolVal"), .bool(true))
        XCTAssertEqual(decoded.value(atPath: "intVal"), .int(1))
        XCTAssertEqual(decoded.value(atPath: "doubleVal"), .double(2.5))
        XCTAssertEqual(decoded.value(atPath: "stringVal"), .string("hello"))
        XCTAssertEqual(decoded.value(atPath: "arrayVal.1"), .string("Accord"))
        XCTAssertEqual(decoded.value(atPath: "arrayVal.2.trim"), .string("Touring"))
        XCTAssertEqual(decoded.value(atPath: "objectVal.brand"), .string("Honda"))
        XCTAssertNil(decoded.value(atPath: "arrayVal.99"))

        XCTAssertFalse(AGUIValue.null.isTruthy)
        XCTAssertFalse(AGUIValue.array([]).isTruthy)
        XCTAssertTrue(AGUIValue.array([.int(0)]).isTruthy)
        XCTAssertFalse(AGUIValue.object([:]).isTruthy)
        XCTAssertTrue(AGUIValue.object(["a": .null]).isTruthy)
        XCTAssertEqual(AGUIValue.null.displayString, "")

        // Round-trip through JSONEncoder/JSONDecoder
        let encoded = try decoded.jsonData(sortedKeys: true)
        let roundTripped = try JSONDecoder().decode(AGUIValue.self, from: encoded)
        XCTAssertEqual(decoded, roundTripped)

        // Round-trip through Foundation JSONSerialization object bridging (preserves Bool vs Int)
        let jsonObject = decoded.toJSONObject()
        let bridged = try XCTUnwrap(AGUIValue.fromJSONObject(jsonObject))
        XCTAssertEqual(bridged.value(atPath: "boolVal"), .bool(true))
        XCTAssertEqual(bridged.value(atPath: "intVal"), .int(1))
        XCTAssertEqual(bridged.value(atPath: "doubleVal"), .double(2.5))
        XCTAssertEqual(bridged.value(atPath: "nullVal"), .null)
        XCTAssertEqual(bridged, decoded)
    }

    func testStateStoreDotPathInterpolationConditionsAndMerge() {
        let store = AGUIStateStore(initialValues: [
            "submission": .object([
                "brand": .string("Toyota"),
                "model": .string("GR86"),
                "isValid": .bool(true)
            ]),
            "cars": .array([.string("Corolla"), .string("GR86")]),
            "emptyList": .array([]),
            "nothing": .null
        ])

        XCTAssertEqual(store.interpolate("Selected: {{submission.brand}} {{submission.model}} (#2={{cars.1}})"),
                       "Selected: Toyota GR86 (#2=GR86)")
        XCTAssertEqual(store.interpolate("Missing: {{submission.unknown}}"),
                       "Missing: {{submission.unknown}}")

        XCTAssertTrue(store.evaluateCondition("submission.isValid"))
        XCTAssertFalse(store.evaluateCondition("!submission.isValid"))
        XCTAssertTrue(store.evaluateCondition("cars"))
        XCTAssertFalse(store.evaluateCondition("emptyList"))
        XCTAssertTrue(store.evaluateCondition("!nothing"))

        store.merge([
            "status": .string("Ready"),
            "emptyList": .array([.string("Supra")])
        ])
        XCTAssertEqual(store["status"], .string("Ready"))
        XCTAssertTrue(store.evaluateCondition("emptyList"))
    }

    func testNetworkRequestURLResolutionAndEncoding() throws {
        // Relative URL resolution
        let base = try XCTUnwrap(URL(string: "https://api.example.com/v1/app.json"))
        let relativeReq = AGUINetworkRequest(
            url: "screens/thanks.json?existing=1",
            baseURL: base,
            method: .get,
            parameters: [
                "brand": .string("Honda"),
                "tags": .array([.string("sedan"), .string("hybrid")]),
                "meta": .object(["year": .int(2026)]),
                "ignored": .null
            ]
        )
        let builtGET = try relativeReq.buildURLRequest(defaultHeaders: ["X-Client": "AGUI"])
        XCTAssertEqual(builtGET.httpMethod, "GET")
        XCTAssertNil(builtGET.httpBody)
        XCTAssertEqual(builtGET.value(forHTTPHeaderField: "X-Client"), "AGUI")
        XCTAssertEqual(builtGET.value(forHTTPHeaderField: "Accept"), "application/json")

        let components = try XCTUnwrap(builtGET.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        XCTAssertEqual(components.host, "api.example.com")
        XCTAssertEqual(components.path, "/v1/screens/thanks.json")
        let queryItems = components.queryItems ?? []
        XCTAssertTrue(queryItems.contains(URLQueryItem(name: "existing", value: "1")))
        XCTAssertTrue(queryItems.contains(URLQueryItem(name: "brand", value: "Honda")))
        XCTAssertTrue(queryItems.contains(URLQueryItem(name: "tags", value: "sedan")))
        XCTAssertTrue(queryItems.contains(URLQueryItem(name: "tags", value: "hybrid")))
        XCTAssertTrue(queryItems.contains(URLQueryItem(name: "meta", value: #"{"year":2026}"#)))
        XCTAssertFalse(queryItems.contains(where: { $0.name == "ignored" }))

        // POST automatic JSON body encoding + header override
        let postReq = AGUINetworkRequest(
            url: "https://api.example.com/reports",
            method: .post,
            headers: ["x-client": "Override", "Authorization": "Bearer abc"],
            parameters: [
                "brand": .string("Rivian"),
                "missingCar": .string("R3X")
            ]
        )
        let builtPOST = try postReq.buildURLRequest(defaultHeaders: ["X-Client": "Default"])
        XCTAssertEqual(builtPOST.httpMethod, "POST")
        XCTAssertEqual(builtPOST.value(forHTTPHeaderField: "x-client"), "Override")
        XCTAssertEqual(builtPOST.value(forHTTPHeaderField: "Content-Type"), "application/json; charset=utf-8")
        let body = try XCTUnwrap(builtPOST.httpBody)
        let decodedBody = try JSONDecoder().decode(AGUIValue.self, from: body)
        XCTAssertEqual(decodedBody.value(atPath: "brand"), .string("Rivian"))
        XCTAssertEqual(decodedBody.value(atPath: "missingCar"), .string("R3X"))

        // Invalid URL / scheme errors
        XCTAssertThrowsError(try AGUINetworkRequest(url: "ftp://example.com/a.json").resolvedURL()) { error in
            XCTAssertEqual(error as? AGUINetworkError, .unsupportedURLScheme("ftp"))
        }
        XCTAssertThrowsError(try AGUINetworkRequest(url: "relative/only.json").resolvedURL()) { error in
            XCTAssertEqual(error as? AGUINetworkError, .invalidURL("relative/only.json"))
        }

        // Case-insensitive HTTP method decoding
        let decodedMethod = try JSONDecoder().decode(AGUIHTTPMethod.self, from: Data(#""post""#.utf8))
        XCTAssertEqual(decodedMethod, .post)
    }

    func testNetworkControllerFetchDocumentAndErrorHandling() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AGUITestURLProtocol.self]
        let session = URLSession(configuration: config)

        let successPath = "/agui-test-doc-\(UUID().uuidString)"
        let errorPath = "/agui-test-error-\(UUID().uuidString)"
        let invalidJSONPath = "/agui-test-bad-json-\(UUID().uuidString)"

        AGUITestURLProtocol.register(path: successPath) { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Adapted"), "yes")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Default"), "ok")
            let bodyData = AGUITestURLProtocol.bodyData(from: request)
            let bodyValue = try bodyData.flatMap { try JSONDecoder().decode(AGUIValue.self, from: $0) }
            XCTAssertEqual(bodyValue?.value(atPath: "brand"), .string("Porsche"))

            let payload = """
            {
              "schemaVersion": "0.2",
              "id": "remote-screen",
              "title": "Thanks",
              "root": { "type": "text", "text": "Received" }
            }
            """
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(payload.utf8))
        }

        AGUITestURLProtocol.register(path: errorPath) { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 503,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data("Service Unavailable".utf8))
        }

        AGUITestURLProtocol.register(path: invalidJSONPath) { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data("not json".utf8))
        }

        defer {
            AGUITestURLProtocol.unregister(path: successPath)
            AGUITestURLProtocol.unregister(path: errorPath)
            AGUITestURLProtocol.unregister(path: invalidJSONPath)
        }

        let logCollector = AGUITestLogCollector()
        let controller = AGUINetworkController(
            session: session,
            defaultHeaders: ["X-Default": "ok"],
            requestAdapter: { req in
                var mutable = req
                mutable.setValue("yes", forHTTPHeaderField: "X-Adapted")
                return mutable
            },
            eventHandler: { entry in
                logCollector.append(entry)
            }
        )

        let doc = try await controller.fetchDocument(
            AGUINetworkRequest(
                url: "https://mock.agui.local\(successPath)",
                method: .post,
                parameters: ["brand": .string("Porsche")]
            )
        )
        XCTAssertEqual(doc.id, "remote-screen")
        XCTAssertEqual(doc.schemaVersion, "0.2")

        do {
            _ = try await controller.fetchDocument(AGUINetworkRequest(url: "https://mock.agui.local\(errorPath)"))
            XCTFail("Expected httpError")
        } catch let error as AGUINetworkError {
            XCTAssertEqual(error, .httpError(statusCode: 503, responseBody: "Service Unavailable"))
        }

        do {
            _ = try await controller.fetchDocument(AGUINetworkRequest(url: "https://mock.agui.local\(invalidJSONPath)"))
            XCTFail("Expected decodingFailed")
        } catch let error as AGUINetworkError {
            if case .decodingFailed = error {
                // Expected
            } else {
                XCTFail("Unexpected network error: \(error)")
            }
        }

        let entries = logCollector.entries
        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(entries[0].statusCode, 200)
        XCTAssertEqual(entries[1].statusCode, 503)
    }
}

private final class AGUITestLogCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [AGUINetworkLogEntry] = []

    var entries: [AGUINetworkLogEntry] {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    func append(_ entry: AGUINetworkLogEntry) {
        lock.lock()
        defer { lock.unlock() }
        storage.append(entry)
    }
}

private final class AGUITestURLProtocol: URLProtocol {
    typealias Handler = (URLRequest) throws -> (HTTPURLResponse, Data)

    private static let lock = NSLock()
    private static var handlers: [String: Handler] = [:]

    static func register(path: String, handler: @escaping Handler) {
        lock.lock()
        defer { lock.unlock() }
        handlers[path] = handler
    }

    static func unregister(path: String) {
        lock.lock()
        defer { lock.unlock() }
        handlers.removeValue(forKey: path)
    }

    static func bodyData(from request: URLRequest) -> Data? {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 1024
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: bufferSize)
            if read > 0 {
                data.append(buffer, count: read)
            } else {
                break
            }
        }
        return data.isEmpty ? nil : data
    }

    override class func canInit(with request: URLRequest) -> Bool {
        true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        let path = request.url?.path ?? ""
        Self.lock.lock()
        let handler = Self.handlers[path]
        Self.lock.unlock()

        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.fileDoesNotExist))
            return
        }

        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
