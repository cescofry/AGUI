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

        if case .textArea(let placeholder, let bind, let minHeight, let autocorrectionDisabled) = children[2].kind {
            XCTAssertEqual(placeholder, "Enter bio")
            XCTAssertEqual(bind, "bio")
            XCTAssertEqual(minHeight, 120)
            XCTAssertEqual(autocorrectionDisabled, false)
        } else {
            XCTFail("Expected textArea node from 'textarea' alias")
        }

        if case .picker(_, let options, _, _, let bind, let pickerStyle) = children[3].kind {
            XCTAssertEqual(bind, "size")
            XCTAssertEqual(pickerStyle, .segmented)
            XCTAssertEqual(options, [
                AGUIPickerOption(label: "Small", value: "Small"),
                AGUIPickerOption(label: "Large", value: "lg", systemImage: "arrow.up")
            ])
        } else {
            XCTFail("Expected picker node")
        }

        if case .datePicker(_, _, let components, _, _, _) = children[4].kind {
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

    // MARK: - Phase 2: Navigation, Screens, Lifecycle, Timers, WebView, Dynamic Picker & Image

    func testNavigationScreensLifecycleAndNewNodesRoundTrip() throws {
        let json = """
        {
          "schemaVersion": "0.2",
          "id": "car-finder",
          "title": "Car Finder",
          "state": {
            "brand": "Honda",
            "car": "Civic",
            "models": ["Civic", "Accord", { "label": "CR-V Hybrid", "value": "crv" }],
            "carImageURL": "https://images.example.com/civic.jpg",
            "isLocked": false
          },
          "styles": {
            "banner": { "padding": 12, "backgroundColor": "#FFE082" }
          },
          "artifacts": {
            "logo": { "kind": "image", "source": { "type": "sfSymbol", "name": "car.fill" } }
          },
          "screens": {
            "details": {
              "title": "Car Details",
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
                "willDeactivate": {
                  "type": "cancelTimer",
                  "id": "countdown"
                }
              },
              "root": {
                "type": "vstack",
                "disabledWhen": "expired",
                "children": [
                  { "type": "text", "text": "{{$input.brand}} {{$input.car}}" },
                  { "type": "image", "url": "{{$input.imageURL}}", "contentMode": "fill" },
                  {
                    "type": "button",
                    "label": "Search Carvana",
                    "action": {
                      "type": "navigate",
                      "presentation": "push",
                      "destination": {
                        "type": "webView",
                        "url": "https://www.carvana.com/cars/{{$input.brand}}",
                        "title": "Carvana"
                      }
                    }
                  },
                  {
                    "type": "button",
                    "label": "Done",
                    "action": { "type": "pop" }
                  }
                ]
              }
            }
          },
          "root": {
            "type": "vstack",
            "children": [
              {
                "type": "picker",
                "label": "Model",
                "optionsBind": "models",
                "placeholder": "Select model",
                "bind": "car"
              },
              {
                "type": "webView",
                "url": "https://example.com/embed",
                "allowsBackForwardNavigationGestures": false
              },
              {
                "type": "button",
                "label": "Details",
                "action": {
                  "type": "navigate",
                  "presentation": "push",
                  "destination": { "type": "screen", "screenId": "details" },
                  "data": {
                    "fromState": { "brand": "brand", "car": "car", "imageURL": "carImageURL" },
                    "static": { "source": "start" }
                  }
                }
              },
              {
                "type": "button",
                "label": "Remote Report",
                "action": {
                  "type": "navigate",
                  "presentation": "modal",
                  "destination": {
                    "type": "remotePayload",
                    "url": "screens/thanks.json",
                    "method": "POST",
                    "headers": { "X-Brand": "{{brand}}" },
                    "title": "Report Received"
                  },
                  "data": { "fromState": ["brand", "car"] }
                }
              }
            ]
          }
        }
        """

        let doc = try AGUICoder.decode(json)
        XCTAssertEqual(doc.screens.count, 1)

        // Embedded screen inherits parent styles/artifacts and keeps isolated state
        let detailsDoc = try XCTUnwrap(doc.makeScreenDocument(screenId: "details"))
        XCTAssertEqual(detailsDoc.title, "Car Details")
        XCTAssertNotNil(detailsDoc.styles["banner"])
        XCTAssertNotNil(detailsDoc.styles["localTag"])
        XCTAssertNotNil(detailsDoc.artifacts["logo"])
        XCTAssertEqual(detailsDoc.state["secondsLeft"], .int(60))
        XCTAssertNil(detailsDoc.state["brand"])
        XCTAssertEqual(detailsDoc.root.disabledWhen, "expired")
        XCTAssertEqual(detailsDoc.lifecycle?.willActivate.count, 1)
        XCTAssertEqual(detailsDoc.lifecycle?.willDeactivate.count, 1)

        // Dynamic picker options conversion
        let dynamicOptions = AGUIPickerOption.fromStateValues(doc.state["models"]?.arrayValue ?? [])
        XCTAssertEqual(dynamicOptions, [
            AGUIPickerOption(label: "Civic", value: "Civic"),
            AGUIPickerOption(label: "Accord", value: "Accord"),
            AGUIPickerOption(label: "CR-V Hybrid", value: "crv")
        ])

        // Round-trip encode/decode
        let encoded = try AGUICoder.encode(doc)
        let roundTripped = try AGUICoder.decode(encoded)
        XCTAssertEqual(doc, roundTripped)
    }

    func testNavigationControllerPushModalDismissAndResolution() throws {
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
        let ctx = AGUIActionExecutionContext(document: doc, sourceURL: baseURL, navigation: nav)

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
        if case .document(let pushedDoc) = nav.path.first?.destination {
            XCTAssertEqual(pushedDoc.title, "Detail Screen")
        } else {
            XCTFail("Expected embedded document route")
        }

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
        XCTAssertEqual(nav.path.count, 2)
        if case .remotePayload(let req) = nav.path.last?.destination {
            XCTAssertEqual(try req.resolvedURL().absoluteString, "https://cdn.example.com/apps/screens/thanks.json")
            XCTAssertEqual(req.method, .post)
            XCTAssertEqual(req.headers["X-Brand"], "Toyota")
            XCTAssertEqual(req.parameters["brand"], .string("Toyota"))
        } else {
            XCTFail("Expected remotePayload route")
        }

        // Present modal webView with interpolated URL + query data
        store.execute(
            .navigate(
                presentation: .modal,
                destination: .webView(url: "https://www.autotrader.com/cars-for-sale/{{brand}}", title: "AutoTrader"),
                data: AGUINavigationData(fromState: ["model": "car"])
            ),
            context: ctx
        )
        XCTAssertNotNil(nav.presentedModal)
        if case .webView(let url) = nav.presentedModal?.destination {
            XCTAssertEqual(url.absoluteString, "https://www.autotrader.com/cars-for-sale/Toyota?model=Supra")
        } else {
            XCTFail("Expected webView route")
        }

        // Child modal controller dismisses parent modal
        let childModalNav = AGUINavigationController(parent: nav)
        childModalNav.dismiss()
        XCTAssertNil(nav.presentedModal)

        // Pop & PopToRoot & Root dismiss
        store.execute(.pop, context: ctx)
        XCTAssertEqual(nav.path.count, 1)
        store.execute(.popToRoot, context: ctx)
        XCTAssertTrue(nav.path.isEmpty)
        store.execute(.dismiss, context: ctx)
        XCTAssertTrue(rootDismissed)
    }

    @MainActor
    func testLifecycleHooksAndTimerCleanupOnDeactivate() async throws {
        let nav = AGUINavigationController()
        let dummyRoute = AGUINavigationRoute(destination: .error("placeholder"))
        nav.push(dummyRoute)
        XCTAssertEqual(nav.path.count, 1)

        let lifecycle = AGUILifecycle(
            willActivate: [
                .setState(key: "status", value: .string("Active")),
                .startTimer(
                    id: "tick",
                    interval: 0.03,
                    repeats: true,
                    actions: [.increment(key: "ticks", amount: .int(1))]
                ),
                .startTimer(
                    id: "autoPop",
                    interval: 0.08,
                    repeats: false,
                    actions: [.pop]
                )
            ],
            willDeactivate: [
                .setState(key: "deactivated", value: .bool(true))
            ]
        )

        let store = AGUIStateStore(initialValues: ["ticks": .int(0), "deactivated": .bool(false)])
        let ctx = AGUIActionExecutionContext(navigation: nav)

        store.activate(
            input: ["brand": .string("Mazda"), "car": .string("MX-5")],
            lifecycle: lifecycle,
            context: ctx
        )
        XCTAssertEqual(store["status"], .string("Active"))
        XCTAssertEqual(store.interpolate("{{$input.brand}} {{$input.car}}"), "Mazda MX-5")
        XCTAssertEqual(store.activeTimerIDs, Set(["tick", "autoPop"]))

        try await Task.sleep(nanoseconds: 140_000_000)
        XCTAssertGreaterThanOrEqual(store["ticks"]?.intValue ?? 0, 2)
        XCTAssertTrue(nav.path.isEmpty, "One-shot timer should have popped the route")

        let ticksBeforeDeactivate = store["ticks"]?.intValue ?? 0
        store.deactivate(lifecycle: lifecycle, context: ctx)
        XCTAssertEqual(store["deactivated"], .bool(true))
        XCTAssertTrue(store.activeTimerIDs.isEmpty)

        try await Task.sleep(nanoseconds: 80_000_000)
        XCTAssertEqual(store["ticks"]?.intValue, ticksBeforeDeactivate, "Cancelled repeating timer should not fire after deactivate")
    }

    @MainActor
    func testRemotePayloadLoaderSuccessAndFailureTransitions() async throws {
        let mock = AGUIMockNetworkController()
        let loader = AGUIRemotePayloadLoader()
        let request = AGUINetworkRequest(url: "https://mock.agui.local/report-received.json")

        // Failure case first
        mock.setResult(.failure(AGUINetworkError.httpError(statusCode: 500, responseBody: "Boom")))
        await loader.load(request: request, using: mock)
        if case .failed(let message) = loader.state {
            XCTAssertTrue(message.contains("500"))
        } else {
            XCTFail("Expected failed state")
        }

        // Retry succeeds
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

    // MARK: - Phase 3: General JavaScript Binder (JavaScriptCore)

    func testJavaScriptBindingsAndActionCodableRoundTrip() throws {
        let json = """
        {
          "schemaVersion": "0.2",
          "id": "js-roundtrip",
          "title": "JS Round Trip",
          "state": { "username": "", "email": "", "country": "" },
          "bindings": [
            {
              "id": "validateForm",
              "type": "javascript",
              "inputs": ["username", "email", "country"],
              "script": "return { state: { canSubmit: Boolean(inputs.username && inputs.email && inputs.country) } };"
            },
            {
              "id": "summary",
              "type": "javascript",
              "inputs": ["username"],
              "output": "greeting",
              "script": "return 'Hi ' + inputs.username;"
            }
          ],
          "screens": {
            "review": {
              "title": "Review",
              "bindings": [
                {
                  "id": "screenBinder",
                  "inputs": ["ready"],
                  "output": "statusText",
                  "script": "return inputs.ready ? 'Ready' : 'Pending';"
                }
              ],
              "root": { "type": "text", "text": "{{statusText}}" }
            }
          },
          "root": {
            "type": "button",
            "label": "Submit",
            "action": {
              "type": "javascript",
              "id": "submitAction",
              "inputs": ["username", "email"],
              "script": "return { actions: [{ type: 'custom', name: 'submit', payload: { user: inputs.username } }] };"
            }
          }
        }
        """

        let doc = try AGUICoder.decode(json)
        XCTAssertEqual(doc.bindings.count, 2)
        let reviewDoc = try XCTUnwrap(doc.makeScreenDocument(screenId: "review"))
        XCTAssertEqual(reviewDoc.bindings.count, 1)

        let reencoded = try AGUICoder.encode(doc)
        let decodedAgain = try AGUICoder.decode(reencoded)
        XCTAssertEqual(doc, decodedAgain)
    }

    func testJavaScriptFormValidationMVPAndPayloadPreparation() {
        let binding = AGUIBinding.javascript(
            id: "validateForm",
            inputs: ["username", "email", "country"],
            script: """
            const user = (inputs.username || "").trim();
            const email = (inputs.email || "").trim();
            const country = (inputs.country || "").trim();
            const emailOk = /^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$/.test(email);
            const valid = user.length > 0 && emailOk && country.length > 0;
            const payload = valid ? { username: user, email: email.toLowerCase(), country: country } : null;
            return {
              state: {
                canSubmit: valid,
                emailError: email.length > 0 && !emailOk ? "Invalid email" : "",
                submissionPayload: payload
              }
            };
            """,
            output: nil
        )

        let store = AGUIStateStore(
            initialValues: [
                "username": .string(""),
                "email": .string(""),
                "country": .string(""),
                "canSubmit": .bool(false)
            ],
            bindings: [binding]
        )

        store.activate(lifecycle: nil)
        XCTAssertEqual(store["canSubmit"], .bool(false))
        XCTAssertEqual(store["emailError"], .string(""))

        store.set("username", to: .string("francesco"))
        store.set("email", to: .string("not-an-email"))
        XCTAssertEqual(store["canSubmit"], .bool(false))
        XCTAssertEqual(store["emailError"], .string("Invalid email"))

        store.set("email", to: .string("Francesco@Example.com"))
        store.set("country", to: .string("US"))
        XCTAssertEqual(store["canSubmit"], .bool(true))
        XCTAssertEqual(store["emailError"], .string(""))
        XCTAssertEqual(store.value(forPath: "submissionPayload.email"), .string("francesco@example.com"))
        XCTAssertEqual(store.value(forPath: "submissionPayload.country"), .string("US"))
    }

    func testJavaScriptCascadingBindingsAndSingleOutputShorthand() {
        let catalogBinding = AGUIBinding.javascript(
            id: "modelsForBrand",
            inputs: ["brand"],
            script: """
            const catalog = {
              Honda: ["Civic", "Accord"],
              Toyota: ["Corolla", "GR86"]
            };
            const models = catalog[inputs.brand] || [];
            const nextCar = models.indexOf(state.car) >= 0 ? state.car : "";
            return { state: { availableCars: models, car: nextCar } };
            """,
            output: nil
        )
        let submitBinding = AGUIBinding.javascript(
            id: "canSubmitForm",
            inputs: ["brand", "car"],
            script: "return Boolean(inputs.brand && inputs.car);",
            output: "canSubmit"
        )

        let store = AGUIStateStore(
            initialValues: [
                "brand": .string(""),
                "car": .string(""),
                "availableCars": .array([]),
                "canSubmit": .bool(false)
            ],
            bindings: [catalogBinding, submitBinding]
        )

        store.activate(lifecycle: nil)
        XCTAssertEqual(store["canSubmit"], .bool(false))

        store.set("brand", to: .string("Honda"))
        XCTAssertEqual(store["availableCars"], .array([.string("Civic"), .string("Accord")]))
        XCTAssertEqual(store["car"], .string(""))
        XCTAssertEqual(store["canSubmit"], .bool(false))

        store.set("car", to: .string("Civic"))
        XCTAssertEqual(store["canSubmit"], .bool(true))

        // Switching brand resets incompatible car and cascades canSubmit back to false
        store.set("brand", to: .string("Toyota"))
        XCTAssertEqual(store["availableCars"], .array([.string("Corolla"), .string("GR86")]))
        XCTAssertEqual(store["car"], .string(""))
        XCTAssertEqual(store["canSubmit"], .bool(false))
    }

    func testJavaScriptWillActivateAndActionEmission() {
        let nav = AGUINavigationController()
        let registry = AGUIActionRegistry()
        var customCaptured: String?
        registry.register("track") { ctx in
            customCaptured = ctx.payload["summary"]?.stringValue
        }

        let lifecycle = AGUILifecycle(
            willActivate: [
                .javascript(
                    id: "hydrateFromInput",
                    inputs: nil,
                    script: """
                    console.log("Hydrating:", input.brand, input.car);
                    return {
                      state: {
                        headline: input.brand + " " + input.car,
                        ready: true
                      },
                      actions: [
                        { type: "custom", name: "track", payload: { summary: input.brand + ":" + input.car } }
                      ]
                    };
                    """,
                    output: nil
                )
            ]
        )

        let store = AGUIStateStore(initialValues: ["headline": .string(""), "ready": .bool(false)])
        let ctx = AGUIActionExecutionContext(registry: registry, navigation: nav)

        store.activate(
            input: ["brand": .string("Porsche"), "car": .string("911")],
            lifecycle: lifecycle,
            context: ctx
        )

        XCTAssertEqual(store["headline"], .string("Porsche 911"))
        XCTAssertEqual(store["ready"], .bool(true))
        XCTAssertEqual(customCaptured, "Porsche:911")
        XCTAssertTrue(store.javascriptLogs.contains { $0.level == .log && $0.message.contains("Hydrating: Porsche 911") })

        // Imperative JS action emitting navigate
        store.execute(
            .javascript(
                id: "openDeals",
                inputs: ["headline"],
                script: """
                return {
                  actions: [{
                    type: "navigate",
                    presentation: "push",
                    destination: { type: "webView", url: "https://example.com/search?q=" + encodeURIComponent(inputs.headline), title: "Deals" }
                  }]
                };
                """,
                output: nil
            ),
            context: ctx
        )

        XCTAssertEqual(nav.path.count, 1)
        if case .webView(let url) = nav.path.first?.destination {
            XCTAssertEqual(url.absoluteString, "https://example.com/search?q=Porsche%20911")
        } else {
            XCTFail("Expected JS-emitted webView navigation route")
        }
    }

    func testJavaScriptErrorIsolationAndCycleProtection() {
        // Syntax error and runtime error do not crash and record diagnostics
        let brokenSyntax = AGUIBinding.javascript(
            id: "badSyntax",
            inputs: ["x"],
            script: "return {{{;",
            output: "out1"
        )
        let runtimeErr = AGUIBinding.javascript(
            id: "runtimeErr",
            inputs: ["x"],
            script: "return missingVar.foo;",
            output: "out2"
        )
        let healthy = AGUIBinding.javascript(
            id: "healthy",
            inputs: ["x"],
            script: "return (inputs.x || 0) * 2;",
            output: "doubled"
        )

        let store = AGUIStateStore(
            initialValues: ["x": .int(5)],
            bindings: [brokenSyntax, runtimeErr, healthy]
        )
        store.activate(lifecycle: nil)
        XCTAssertEqual(store["doubled"], .int(10))
        XCTAssertGreaterThanOrEqual(store.javascriptLogs.filter { $0.level == .error }.count, 2)

        // Infinite mutual cycle stops cleanly at maxBindingCascadeDepth
        let ping = AGUIBinding.javascript(
            id: "ping",
            inputs: ["a"],
            script: "return { state: { b: (inputs.a || 0) + 1 } };",
            output: nil
        )
        let pong = AGUIBinding.javascript(
            id: "pong",
            inputs: ["b"],
            script: "return { state: { a: (inputs.b || 0) + 1 } };",
            output: nil
        )
        let cyclicStore = AGUIStateStore(
            initialValues: ["a": .int(0), "b": .int(0)],
            bindings: [ping, pong]
        )
        cyclicStore.set("a", to: .int(1))
        XCTAssertTrue(cyclicStore.javascriptLogs.contains { $0.level == .warn && $0.message.contains("cycle") })
    }

    // MARK: - Phase 5: Portable Skill Examples & Car-Finder Stress Test Verification

    @MainActor
    func testAllSkillExamplePayloadsDecodeWithoutUnknownsAndRunCarFinderFlow() throws {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // AGUITests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // AGUI
            .deletingLastPathComponent() // Packages
            .deletingLastPathComponent() // repo root
        let examplesDir = repoRoot
            .appendingPathComponent("skills")
            .appendingPathComponent("agui-payload-authoring")
            .appendingPathComponent("examples")

        let files = try FileManager.default.contentsOfDirectory(at: examplesDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        XCTAssertGreaterThanOrEqual(files.count, 3, "Expected golden example payloads in skills/agui-payload-authoring/examples/")

        var docsByName: [String: AGUIDocument] = [:]
        for fileURL in files {
            let data = try Data(contentsOf: fileURL)
            let doc = try AGUICoder.decode(data)
            XCTAssertEqual(doc.schemaVersion, "0.2", "Expected schema v0.2 in \(fileURL.lastPathComponent)")
            assertNoUnknowns(in: doc, fileName: fileURL.lastPathComponent)
            docsByName[fileURL.lastPathComponent] = doc
        }

        // End-to-end JavaScriptCore verification of Car Finder (Screens A, B, C, and Remote Screen D)
        let carApp = try XCTUnwrap(docsByName["car-finder-app.json"])
        let reportReceivedDoc = try XCTUnwrap(docsByName["car-finder-report-received.json"])

        // Screen A: dependent brand -> 10 models picker & submit gating
        let storeA = AGUIStateStore(initialValues: carApp.state, bindings: carApp.bindings)
        storeA.activate(lifecycle: carApp.lifecycle)
        XCTAssertEqual(storeA["canSubmit"], .bool(false))

        storeA.set("selectedBrand", to: .string("Honda"))
        XCTAssertEqual(storeA["availableCars"]?.arrayValue?.count, 10)
        XCTAssertEqual(storeA["canSubmit"], .bool(false))
        storeA.set("selectedCar", to: .string("Civic"))
        XCTAssertEqual(storeA["canSubmit"], .bool(true))

        storeA.set("selectedBrand", to: .string("Tesla"))
        XCTAssertEqual(storeA["selectedCar"], .string(""))
        XCTAssertEqual(storeA["availableCars"]?.arrayValue?.count, 10)
        XCTAssertEqual(storeA["canSubmit"], .bool(false))
        storeA.set("selectedCar", to: .string("Model 3"))
        XCTAssertEqual(storeA["canSubmit"], .bool(true))

        // Screen B: car details, third-party image URL, deal WebView URLs, and 60s countdown expiration
        let detailsDoc = try XCTUnwrap(carApp.makeScreenDocument(screenId: "carDetails"))
        let storeB = AGUIStateStore(initialValues: detailsDoc.state, bindings: detailsDoc.bindings)
        let nav = AGUINavigationController()
        nav.push(AGUINavigationRoute(destination: .document(detailsDoc)))
        let ctxB = AGUIActionExecutionContext(document: detailsDoc, navigation: nav)

        storeB.activate(
            input: ["brand": .string("Tesla"), "car": .string("Model 3")],
            lifecycle: detailsDoc.lifecycle,
            context: ctxB
        )
        XCTAssertEqual(storeB["formattedTimer"], .string("01:00"))
        XCTAssertEqual(storeB["offersExpired"], .bool(false))
        XCTAssertTrue(storeB["carImageURL"]?.stringValue?.contains("cdn.imagin.studio") ?? false)
        XCTAssertTrue(storeB["carvanaURL"]?.stringValue?.contains("tesla-model-3") ?? false)
        XCTAssertTrue(storeB["autotraderURL"]?.stringValue?.contains("tesla/model-3") ?? false)
        XCTAssertTrue(storeB.activeTimerIDs.contains("offerCountdown"))

        // Simulate countdown hitting 0 -> error banner, controls locked, 5s redirect timer armed
        storeB.set("secondsRemaining", to: .int(0))
        XCTAssertEqual(storeB["offersExpired"], .bool(true))
        XCTAssertFalse(storeB.activeTimerIDs.contains("offerCountdown"))
        XCTAssertTrue(storeB.activeTimerIDs.contains("redirectAfterExpiry"))

        storeB.deactivate(lifecycle: detailsDoc.lifecycle, context: ctxB)
        XCTAssertTrue(storeB.activeTimerIDs.isEmpty)

        // Screen C: segmented control validation (missing car vs missing brand)
        let reportDoc = try XCTUnwrap(carApp.makeScreenDocument(screenId: "reportMissing"))
        let storeC = AGUIStateStore(initialValues: reportDoc.state, bindings: reportDoc.bindings)
        storeC.activate(lifecycle: reportDoc.lifecycle)
        XCTAssertEqual(storeC["isCarMode"], .bool(true))
        XCTAssertEqual(storeC["canSubmitReport"], .bool(false))

        storeC.set("reportBrand", to: .string("Toyota"))
        storeC.set("missingCarName", to: .string("Supra"))
        XCTAssertEqual(storeC["canSubmitReport"], .bool(true))
        XCTAssertEqual(storeC["submittedBrand"], .string("Toyota"))
        XCTAssertEqual(storeC["submittedCar"], .string("Supra"))

        storeC.set("reportType", to: .string("brand"))
        XCTAssertEqual(storeC["isBrandMode"], .bool(true))
        XCTAssertEqual(storeC["canSubmitReport"], .bool(false))
        storeC.set("missingBrandName", to: .string("Rivian"))
        XCTAssertEqual(storeC["canSubmitReport"], .bool(true))
        XCTAssertEqual(storeC["submittedBrand"], .string("Rivian"))
        XCTAssertEqual(storeC["submittedCar"], .string(""))

        // Screen D: remote report-received confirmation
        let storeDCar = AGUIStateStore(initialValues: reportReceivedDoc.state, bindings: reportReceivedDoc.bindings)
        storeDCar.activate(
            input: ["reportType": .string("car"), "brand": .string("Toyota"), "car": .string("Supra")],
            lifecycle: reportReceivedDoc.lifecycle
        )
        XCTAssertEqual(storeDCar["hasReportedCar"], .bool(true))
        XCTAssertTrue(storeDCar["thankYouBody"]?.stringValue?.contains("Toyota Supra") ?? false)

        let storeDBrand = AGUIStateStore(initialValues: reportReceivedDoc.state, bindings: reportReceivedDoc.bindings)
        storeDBrand.activate(
            input: ["reportType": .string("brand"), "brand": .string("Rivian"), "car": .string("")],
            lifecycle: reportReceivedDoc.lifecycle
        )
        XCTAssertEqual(storeDBrand["hasReportedCar"], .bool(false))
        XCTAssertTrue(storeDBrand["thankYouBody"]?.stringValue?.contains("Rivian") ?? false)
    }

    private func assertNoUnknowns(in document: AGUIDocument, fileName: String) {
        func checkActions(_ actions: [AGUIAction]) {
            for action in actions {
                if case .unknown(let type) = action {
                    XCTFail("Unknown action '\(type)' in \(fileName)")
                } else if case .sequence(let nested) = action {
                    checkActions(nested)
                } else if case .startTimer(_, _, _, let nested) = action {
                    checkActions(nested)
                }
            }
        }

        func checkNode(_ node: AGUINode) {
            switch node.kind {
            case .unknown(let type):
                XCTFail("Unknown node '\(type)' in \(fileName)")
            case .vstack(_, _, let children),
                 .hstack(_, _, let children),
                 .zstack(_, let children),
                 .scroll(_, _, let children):
                children.forEach(checkNode)
            case .button(_, _, let actions, _):
                checkActions(actions)
            default:
                break
            }
        }

        func checkBindings(_ bindings: [AGUIBinding]) {
            for binding in bindings {
                if case .unknown(let type) = binding {
                    XCTFail("Unknown binding '\(type)' in \(fileName)")
                }
            }
        }

        checkNode(document.root)
        checkBindings(document.bindings)
        if let lc = document.lifecycle {
            checkActions(lc.willActivate)
            checkActions(lc.willDeactivate)
        }
        for (_, screen) in document.screens {
            checkNode(screen.root)
            checkBindings(screen.bindings)
            if let lc = screen.lifecycle {
                checkActions(lc.willActivate)
                checkActions(lc.willDeactivate)
            }
        }
    }
}

private final class AGUIMockNetworkController: AGUINetworkControlling, @unchecked Sendable {
    private let lock = NSLock()
    private var nextResult: Result<AGUINetworkResponse, Error> = .failure(AGUINetworkError.invalidResponse)

    func setResult(_ result: Result<AGUINetworkResponse, Error>) {
        lock.lock()
        defer { lock.unlock() }
        nextResult = result
    }

    func send(_ request: AGUINetworkRequest) async throws -> AGUINetworkResponse {
        let result = lock.withLock { nextResult }
        return try result.get()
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
