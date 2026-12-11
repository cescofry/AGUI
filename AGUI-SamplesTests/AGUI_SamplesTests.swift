import XCTest
import AGUI
@testable import AGUI_Samples

final class AGUI_SamplesTests: XCTestCase {

    // MARK: - AGUI Core Schema & Styling Tests

    func testDecodeAndEncodeRoundTrip() throws {
        let json = """
        {
          "schemaVersion": "0.2",
          "id": "roundtrip-app",
          "title": "Round Trip",
          "description": "Verifies Codable round-tripping.",
          "icon": "star.fill",
          "state": {
            "count": 42,
            "ratio": 1.5,
            "enabled": true,
            "label": "Hello"
          },
          "styles": {
            "title": {
              "font": "title",
              "fontWeight": "bold",
              "foregroundColor": "#FF0000",
              "padding": { "top": 4, "leading": 8, "bottom": 4, "trailing": 8 },
              "maxWidth": "infinity"
            }
          },
          "artifacts": {
            "icon": {
              "kind": "image",
              "source": { "type": "sfSymbol", "name": "sparkles" }
            }
          },
          "root": {
            "type": "vstack",
            "spacing": 12,
            "alignment": "leading",
            "children": [
              { "type": "text", "text": "{{label}} ({{count}})", "style": "title" },
              { "type": "image", "artifactId": "icon", "contentMode": "fit" },
              { "type": "divider" },
              { "type": "spacer", "minLength": 8 },
              {
                "type": "button",
                "label": "Bump",
                "action": { "type": "increment", "key": "count", "amount": 1 }
              }
            ]
          }
        }
        """

        let decoded = try AGUICoder.decode(json)
        XCTAssertEqual(decoded.schemaVersion, "0.2")
        XCTAssertEqual(decoded.state["count"], .int(42))
        XCTAssertEqual(decoded.state["ratio"], .double(1.5))
        XCTAssertEqual(decoded.state["enabled"], .bool(true))
        XCTAssertEqual(decoded.state["label"], .string("Hello"))

        let reencoded = try AGUICoder.encode(decoded)
        let decodedAgain = try AGUICoder.decode(reencoded)
        XCTAssertEqual(decoded, decodedAgain)
    }

    func testStylePrecedenceAndHexColorParsing() throws {
        let document = AGUIDocument(
            id: "styles-test",
            title: "Styles",
            styles: [
                "base": AGUIStyle(font: .body, foregroundColor: "primary", padding: AGUIPadding(all: 8)),
                "emphasis": AGUIStyle(font: .title2, fontWeight: .bold, foregroundColor: "#D93829")
            ],
            root: AGUINode(
                kind: .text(text: "Styled", lineLimit: nil, multilineAlignment: nil),
                style: "base",
                styles: ["emphasis"],
                inlineStyle: AGUIStyle(cornerRadius: 12)
            )
        )

        let resolved = document.resolvedStyle(for: document.root)
        XCTAssertEqual(resolved.font, .title2)
        XCTAssertEqual(resolved.fontWeight, .bold)
        XCTAssertEqual(resolved.foregroundColor, "#D93829")
        XCTAssertEqual(resolved.padding, AGUIPadding(all: 8))
        XCTAssertEqual(resolved.cornerRadius, 12)

        let rgb = try XCTUnwrap(AGUIColorParser.parseHex("#FF8000"))
        XCTAssertEqual(rgb.red, 1.0, accuracy: 0.001)
        XCTAssertEqual(rgb.green, 128.0 / 255.0, accuracy: 0.001)
        XCTAssertEqual(rgb.blue, 0.0, accuracy: 0.001)
        XCTAssertEqual(rgb.alpha, 1.0, accuracy: 0.001)

        let rgba = try XCTUnwrap(AGUIColorParser.parseHex("#0000FF80"))
        XCTAssertEqual(rgba.blue, 1.0, accuracy: 0.001)
        XCTAssertEqual(rgba.alpha, 128.0 / 255.0, accuracy: 0.001)
        XCTAssertNil(AGUIColorParser.parseHex("not-a-hex"))
    }

    func testStateInterpolationConditionsAndActions() {
        let store = AGUIStateStore(initialValues: [
            "tapCount": .int(1),
            "showBanner": .bool(true),
            "status": .string("Initial")
        ])

        XCTAssertEqual(store.interpolate("Count={{tapCount}}, status={{ status }}"), "Count=1, status=Initial")
        XCTAssertEqual(store.interpolate("Keep {{missingKey}} verbatim"), "Keep {{missingKey}} verbatim")
        XCTAssertTrue(store.evaluateCondition("showBanner"))
        XCTAssertFalse(store.evaluateCondition("!showBanner"))

        let registry = AGUIActionRegistry()
        var customCaptured: String?
        registry.register("notify") { context in
            customCaptured = context.payload["text"]?.displayString
            context.state.set("status", to: .string("Notified"))
        }

        store.execute(
            .sequence(actions: [
                .increment(key: "tapCount", amount: .int(4)),
                .toggle(key: "showBanner"),
                .custom(name: "notify", payload: ["text": .string("Ping!")])
            ]),
            registry: registry
        )

        XCTAssertEqual(store["tapCount"], .int(5))
        XCTAssertEqual(store["showBanner"], .bool(false))
        XCTAssertEqual(store["status"], .string("Notified"))
        XCTAssertEqual(customCaptured, "Ping!")
        XCTAssertTrue(store.evaluateCondition("!showBanner"))

        store.execute(.resetState)
        XCTAssertEqual(store["tapCount"], .int(1))
        XCTAssertEqual(store["showBanner"], .bool(true))
        XCTAssertEqual(store["status"], .string("Initial"))
    }

    func testUnknownNodesAndActionsDecodeSafely() throws {
        let json = """
        {
          "id": "future-payload",
          "title": "Future",
          "root": {
            "type": "vstack",
            "children": [
              { "type": "futureWidget", "foo": "bar" },
              {
                "type": "button",
                "label": "Run",
                "action": { "type": "teleport", "destination": "mars" }
              }
            ]
          }
        }
        """

        let document = try AGUICoder.decode(json)
        guard case .vstack(_, _, let children) = document.root.kind else {
            return XCTFail("Expected vstack root")
        }
        XCTAssertEqual(children.count, 2)
        XCTAssertEqual(children[0].kind, .unknown(type: "futureWidget"))
        if case .button(_, _, let actions, _) = children[1].kind {
            XCTAssertEqual(actions, [.unknown(type: "teleport")])
        } else {
            XCTFail("Expected button child")
        }
    }

    func testBase64ArtifactDecodingSupportsDataURIAndRawBase64() throws {
        let sampleBytes = Data([0x89, 0x50, 0x4E, 0x47])
        let encoded = sampleBytes.base64EncodedString()

        XCTAssertEqual(AGUIArtifactDecoder.decodeBase64Data(encoded), sampleBytes)
        XCTAssertEqual(AGUIArtifactDecoder.decodeBase64Data("data:image/png;base64,\(encoded)"), sampleBytes)
    }

    // MARK: - AGUI-Samples Bundled Showcase & Persistence Tests

    func testBundledShowcaseLoadsAndContainsValidEmbeddedArtifact() throws {
        let tempStorage = FileManager.default.temporaryDirectory
            .appendingPathComponent("agui-tests-\(UUID().uuidString)")
            .appendingPathComponent("payloads.json")

        let library = PayloadLibraryStore(storageURL: tempStorage, bundle: .main)
        let showcase = try XCTUnwrap(library.payloads.first)

        XCTAssertTrue(showcase.isBundled)
        XCTAssertEqual(showcase.document.id, "agui-v0.2-showcase")
        XCTAssertEqual(showcase.document.schemaVersion, "0.2")

        let badge = try XCTUnwrap(showcase.document.artifacts["embeddedBadge"])
        if case .base64(let rawData) = badge.source {
            let decoded = try XCTUnwrap(AGUIArtifactDecoder.decodeBase64Data(rawData))
            XCTAssertTrue(decoded.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        } else {
            XCTFail("Expected base64 image artifact for embeddedBadge")
        }

        // Verify the showcase exercises all catalogue views, navigation, lifecycle, timers, dynamic controls, and JS binders with zero unknowns.
        var allNodes: [AGUINode] = []
        var allActions: [AGUIAction] = []
        var allBindings: [AGUIBinding] = showcase.document.bindings

        func collectActions(_ actions: [AGUIAction]) {
            for action in actions {
                allActions.append(action)
                switch action {
                case .sequence(let nested), .startTimer(_, _, _, let nested):
                    collectActions(nested)
                default:
                    break
                }
            }
        }

        func collect(_ node: AGUINode) {
            allNodes.append(node)
            switch node.kind {
            case .vstack(_, _, let children),
                 .hstack(_, _, let children),
                 .zstack(_, let children),
                 .scroll(_, _, let children):
                children.forEach(collect)
            case .button(_, _, let actions, _):
                collectActions(actions)
            default:
                break
            }
        }

        collect(showcase.document.root)
        if let lifecycle = showcase.document.lifecycle {
            collectActions(lifecycle.willActivate)
            collectActions(lifecycle.willDeactivate)
        }
        for (_, screen) in showcase.document.screens {
            allBindings.append(contentsOf: screen.bindings)
            collect(screen.root)
            if let lifecycle = screen.lifecycle {
                collectActions(lifecycle.willActivate)
                collectActions(lifecycle.willDeactivate)
            }
        }

        let allKinds = allNodes.map(\.kind)
        XCTAssertFalse(allKinds.contains { if case .unknown = $0 { return true }; return false })
        XCTAssertFalse(allActions.contains { if case .unknown = $0 { return true }; return false })
        XCTAssertFalse(allBindings.contains { if case .unknown = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .toggle = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .textField = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .textArea = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .picker = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .picker(_, _, let optionsBind, _, _, _) = $0 { return optionsBind != nil }; return false })
        XCTAssertTrue(allKinds.contains { if case .image(_, _, let url, _, _) = $0 { return url != nil }; return false })
        XCTAssertTrue(allKinds.contains { if case .datePicker = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .slider = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .link = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .map = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .webView = $0 { return true }; return false })
        XCTAssertTrue(allNodes.contains { $0.disabledWhen != nil })

        // Verify screens, navigation destinations, lifecycle, timers, and JS binders are exercised.
        XCTAssertNotNil(showcase.document.screens["details"])
        XCTAssertNotNil(showcase.document.screens["quickModal"])
        XCTAssertNotNil(showcase.document.screens["jsForm"])
        XCTAssertNotNil(showcase.document.screens["jsFormSuccess"])
        XCTAssertFalse(showcase.document.screens["details"]?.lifecycle?.willActivate.isEmpty ?? true)
        XCTAssertFalse(showcase.document.screens["details"]?.lifecycle?.willDeactivate.isEmpty ?? true)
        XCTAssertTrue(allBindings.contains { if case .javascript = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .javascript = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .navigate(.push, .screen, _) = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .navigate(.modal, .screen, _) = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .navigate(.push, .remotePayload, _) = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .navigate(.push, .webView, _) = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .startTimer = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .cancelTimer = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .pop = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .popToRoot = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .dismiss = $0 { return true }; return false })

        // Execute the showcase's embedded jsForm screen reactive binder end-to-end to verify zero runtime JS bugs.
        let jsFormDoc = try XCTUnwrap(showcase.document.makeScreenDocument(screenId: "jsForm"))
        let formStore = AGUIStateStore(initialValues: jsFormDoc.state, bindings: jsFormDoc.bindings)
        formStore.activate(lifecycle: jsFormDoc.lifecycle)
        XCTAssertEqual(formStore["canSubmit"], .bool(false))
        formStore.set("formUsername", to: .string("alex"))
        formStore.set("formEmail", to: .string("alex@example.com"))
        formStore.set("formCountry", to: .string("Italy"))
        XCTAssertEqual(formStore["canSubmit"], .bool(true))
        XCTAssertEqual(formStore.value(forPath: "submissionPayload.email"), .string("alex@example.com"))
    }

    func testNewViewsCodableBindingsAndLinkResolution() throws {
        let json = """
        {
          "schemaVersion": "0.2",
          "id": "views-roundtrip",
          "title": "Views Roundtrip",
          "state": {
            "enabled": true,
            "query": "hello",
            "notes": "line 1\\nline 2",
            "choice": "b",
            "date": "2026-12-11",
            "amount": 40
          },
          "artifacts": {
            "manual": {
              "kind": "pdf",
              "source": { "type": "url", "url": "https://example.com/manual.pdf" }
            }
          },
          "root": {
            "type": "vstack",
            "children": [
              { "type": "toggle", "label": "Enabled", "bind": "enabled" },
              { "type": "textField", "placeholder": "Search", "bind": "query", "keyboardType": "default" },
              { "type": "textArea", "placeholder": "Notes", "bind": "notes", "minHeight": 100 },
              { "type": "picker", "label": "Choice", "options": ["a", "b"], "bind": "choice" },
              { "type": "datePicker", "label": "Date", "bind": "date", "displayedComponents": ["date"] },
              { "type": "slider", "min": 0, "max": 100, "step": 10, "bind": "amount" },
              { "type": "link", "label": "Manual", "artifactId": "manual" },
              {
                "type": "map",
                "latitude": 51.5072,
                "longitude": -0.1276,
                "markers": [
                  { "title": "London", "latitude": 51.5072, "longitude": -0.1276, "tint": "blue" }
                ]
              }
            ]
          }
        }
        """

        let decoded = try AGUICoder.decode(json)
        let reencoded = try AGUICoder.encode(decoded)
        let decodedAgain = try AGUICoder.decode(reencoded)
        XCTAssertEqual(decoded, decodedAgain)

        let store = AGUIStateStore(initialValues: decoded.state)
        let toggleBinding = store.boolBinding(for: "enabled")
        toggleBinding.wrappedValue = false
        XCTAssertEqual(store["enabled"], .bool(false))

        let textBinding = store.stringBinding(for: "notes")
        textBinding.wrappedValue = "updated\nnotes"
        XCTAssertEqual(store["notes"], .string("updated\nnotes"))

        let sliderBinding = store.doubleBinding(for: "amount", clampedTo: 0...100)
        sliderBinding.wrappedValue = 80
        XCTAssertEqual(store["amount"], .double(80))

        let resolvedURL = AGUILinkResolver.resolveURL(
            url: nil,
            artifactId: "manual",
            artifacts: decoded.artifacts,
            store: store
        )
        XCTAssertEqual(resolvedURL?.absoluteString, "https://example.com/manual.pdf")
    }

    func testPayloadLibraryStoreImportsPersistsAndDeletesPayloads() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("agui-store-\(UUID().uuidString)", isDirectory: true)
        let storageURL = tempDir.appendingPathComponent("saved.json")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = PayloadLibraryStore(storageURL: storageURL, bundle: .main)
        let initialCount = library.payloads.count

        let sampleJSON = """
        {
          "schemaVersion": "0.2",
          "id": "custom-imported-app",
          "title": "Imported App",
          "root": { "type": "text", "text": "Hello" }
        }
        """
        let imported = try library.importJSONData(Data(sampleJSON.utf8), source: .file("sample.json"))
        XCTAssertEqual(imported.document.title, "Imported App")
        XCTAssertEqual(library.payloads.count, initialCount + 1)

        // Reload from disk in a fresh store instance to verify persistence.
        let reloadedLibrary = PayloadLibraryStore(storageURL: storageURL, bundle: .main)
        XCTAssertTrue(reloadedLibrary.payloads.contains(where: { $0.id == "custom-imported-app" }))

        // Bundled showcase cannot be deleted; user payload can be deleted.
        if let bundled = reloadedLibrary.payloads.first(where: { $0.isBundled }) {
            reloadedLibrary.delete(bundled)
            XCTAssertTrue(reloadedLibrary.payloads.contains(where: { $0.id == bundled.id }))
        }
        reloadedLibrary.delete(imported)
        XCTAssertFalse(reloadedLibrary.payloads.contains(where: { $0.id == "custom-imported-app" }))
    }

    func testPayloadLibraryStoreRejectsInvalidURLScheme() async {
        let tempStorage = FileManager.default.temporaryDirectory
            .appendingPathComponent("agui-url-\(UUID().uuidString)")
            .appendingPathComponent("saved.json")
        let library = PayloadLibraryStore(storageURL: tempStorage, bundle: .main)

        do {
            _ = try await library.importFromURL("ftp://example.com/app.json")
            XCTFail("Expected invalidURL error")
        } catch let error as PayloadLibraryError {
            if case .invalidURL = error {
                // Expected
            } else {
                XCTFail("Unexpected PayloadLibraryError: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testPayloadLibraryStoreImportsFromURLUsingNetworkController() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("agui-net-import-\(UUID().uuidString)", isDirectory: true)
        let storageURL = tempDir.appendingPathComponent("saved.json")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mock = SamplesMockNetworkController()
        let json = """
        {
          "schemaVersion": "0.2",
          "id": "url-loaded-app",
          "title": "URL Loaded App",
          "root": { "type": "text", "text": "Fetched via AGUINetworkController" }
        }
        """
        mock.setResult(.success(AGUINetworkResponse(data: Data(json.utf8), statusCode: 200)))

        let library = PayloadLibraryStore(storageURL: storageURL, bundle: .main, networkController: mock)
        let saved = try await library.importFromURL("https://example.com/app.json")
        XCTAssertEqual(saved.document.id, "url-loaded-app")
        XCTAssertEqual(saved.source, .url("https://example.com/app.json"))
    }

    // MARK: - Phase 1: Structured AGUIValue & AGUINetworkController Tests

    func testStructuredAGUIValueAndDotPathStateStore() throws {
        let json = """
        {
          "nullVal": null,
          "boolVal": true,
          "intVal": 1,
          "doubleVal": 3.5,
          "stringVal": "Civic",
          "arrayVal": ["Civic", "Accord", { "trim": "Sport" }],
          "objectVal": {
            "brand": "Honda",
            "isValid": true
          }
        }
        """

        let value = try JSONDecoder().decode(AGUIValue.self, from: Data(json.utf8))
        XCTAssertEqual(value.value(atPath: "nullVal"), .null)
        XCTAssertEqual(value.value(atPath: "boolVal"), .bool(true))
        XCTAssertEqual(value.value(atPath: "intVal"), .int(1))
        XCTAssertEqual(value.value(atPath: "doubleVal"), .double(3.5))
        XCTAssertEqual(value.value(atPath: "arrayVal.2.trim"), .string("Sport"))
        XCTAssertEqual(value.value(atPath: "objectVal.brand"), .string("Honda"))

        // Foundation JSON object round-trip preserves Bool vs Int
        let bridged = try XCTUnwrap(AGUIValue.fromJSONObject(value.toJSONObject()))
        XCTAssertEqual(bridged, value)

        let store = AGUIStateStore(initialValues: [
            "selection": .object([
                "brand": .string("Toyota"),
                "model": .string("GR86"),
                "ready": .bool(true)
            ]),
            "models": .array([.string("Corolla"), .string("GR86")]),
            "empty": .null
        ])

        XCTAssertEqual(
            store.interpolate("{{selection.brand}} {{selection.model}} / {{models.0}}"),
            "Toyota GR86 / Corolla"
        )
        XCTAssertTrue(store.evaluateCondition("selection.ready"))
        XCTAssertFalse(store.evaluateCondition("!selection.ready"))
        XCTAssertFalse(store.evaluateCondition("empty"))
        XCTAssertTrue(store.evaluateCondition("!empty"))

        store.merge(["status": .string("Loaded"), "empty": .string("NotEmpty")])
        XCTAssertEqual(store["status"], .string("Loaded"))
        XCTAssertTrue(store.evaluateCondition("empty"))
    }

    func testNetworkRequestEncodingAndRelativeResolution() throws {
        let base = try XCTUnwrap(URL(string: "https://api.example.com/v2/index.json"))
        let getRequest = AGUINetworkRequest(
            url: "screens/report-received.json?src=app",
            baseURL: base,
            method: .get,
            parameters: [
                "brand": .string("Mazda"),
                "models": .array([.string("MX-5"), .string("CX-5")]),
                "extra": .object(["count": .int(2)]),
                "skip": .null
            ]
        )

        let builtGET = try getRequest.buildURLRequest(defaultHeaders: ["X-App": "AGUI-Samples"])
        XCTAssertEqual(builtGET.httpMethod, "GET")
        XCTAssertNil(builtGET.httpBody)
        XCTAssertEqual(builtGET.value(forHTTPHeaderField: "X-App"), "AGUI-Samples")

        let components = try XCTUnwrap(builtGET.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        XCTAssertEqual(components.path, "/v2/screens/report-received.json")
        let items = components.queryItems ?? []
        XCTAssertTrue(items.contains(URLQueryItem(name: "src", value: "app")))
        XCTAssertTrue(items.contains(URLQueryItem(name: "brand", value: "Mazda")))
        XCTAssertTrue(items.contains(URLQueryItem(name: "models", value: "MX-5")))
        XCTAssertTrue(items.contains(URLQueryItem(name: "models", value: "CX-5")))
        XCTAssertTrue(items.contains(URLQueryItem(name: "extra", value: #"{"count":2}"#)))
        XCTAssertFalse(items.contains(where: { $0.name == "skip" }))

        let postRequest = AGUINetworkRequest(
            url: "https://api.example.com/v2/report",
            method: .post,
            headers: ["x-app": "Override"],
            parameters: ["brand": .string("Subaru"), "car": .string("WRX")]
        )
        let builtPOST = try postRequest.buildURLRequest(defaultHeaders: ["X-App": "Default"])
        XCTAssertEqual(builtPOST.httpMethod, "POST")
        XCTAssertEqual(builtPOST.value(forHTTPHeaderField: "x-app"), "Override")
        XCTAssertEqual(builtPOST.value(forHTTPHeaderField: "Content-Type"), "application/json; charset=utf-8")
        let bodyData = try XCTUnwrap(builtPOST.httpBody)
        let decodedBody = try JSONDecoder().decode(AGUIValue.self, from: bodyData)
        XCTAssertEqual(decodedBody.value(atPath: "brand"), .string("Subaru"))
        XCTAssertEqual(decodedBody.value(atPath: "car"), .string("WRX"))

        XCTAssertThrowsError(try AGUINetworkRequest(url: "ftp://example.com/a.json").resolvedURL()) { error in
            XCTAssertEqual(error as? AGUINetworkError, .unsupportedURLScheme("ftp"))
        }
    }

    func testNetworkControllerFetchesRemoteDocumentAndHandlesErrors() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SamplesTestURLProtocol.self]
        let session = URLSession(configuration: config)

        let okPath = "/samples-ok-\(UUID().uuidString)"
        let errPath = "/samples-err-\(UUID().uuidString)"

        SamplesTestURLProtocol.register(path: okPath) { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Token"), "secret")
            let bodyData = SamplesTestURLProtocol.bodyData(from: request)
            let bodyValue = try bodyData.flatMap { try JSONDecoder().decode(AGUIValue.self, from: $0) }
            XCTAssertEqual(bodyValue?.value(atPath: "reportType"), .string("car"))

            let json = """
            {
              "schemaVersion": "0.2",
              "id": "report-received",
              "title": "Report Received",
              "root": { "type": "text", "text": "Thank you!" }
            }
            """
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(json.utf8))
        }

        SamplesTestURLProtocol.register(path: errPath) { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 404,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, Data("Not Found".utf8))
        }

        defer {
            SamplesTestURLProtocol.unregister(path: okPath)
            SamplesTestURLProtocol.unregister(path: errPath)
        }

        let collector = SamplesTestLogCollector()
        let controller = AGUINetworkController(
            session: session,
            requestAdapter: { req in
                var adapted = req
                adapted.setValue("secret", forHTTPHeaderField: "X-Token")
                return adapted
            },
            eventHandler: { entry in
                collector.append(entry)
            }
        )

        let doc = try await controller.fetchDocument(
            AGUINetworkRequest(
                url: "https://mock.agui.local\(okPath)",
                method: .post,
                parameters: ["reportType": .string("car")]
            )
        )
        XCTAssertEqual(doc.id, "report-received")
        XCTAssertEqual(doc.schemaVersion, "0.2")

        do {
            _ = try await controller.fetchDocument(AGUINetworkRequest(url: "https://mock.agui.local\(errPath)"))
            XCTFail("Expected HTTP 404 error")
        } catch let error as AGUINetworkError {
            XCTAssertEqual(error, .httpError(statusCode: 404, responseBody: "Not Found"))
        }

        XCTAssertEqual(collector.entries.count, 2)
        XCTAssertEqual(collector.entries[0].statusCode, 200)
        XCTAssertEqual(collector.entries[1].statusCode, 404)
    }

    // MARK: - Phase 2: Navigation, WebView, Lifecycle, Timers & Dynamic Controls Tests

    @MainActor
    func testPhase2NavigationScreensLifecycleAndTimers() async throws {
        let json = """
        {
          "schemaVersion": "0.2",
          "id": "car-mvp",
          "title": "Car Picker",
          "state": {
            "brand": "Honda",
            "car": "Civic",
            "cars": ["Civic", "Accord"]
          },
          "styles": {
            "card": { "padding": 16, "cornerRadius": 12 }
          },
          "screens": {
            "details": {
              "title": "Details",
              "state": { "ticks": 0, "expired": false },
              "lifecycle": {
                "willActivate": [
                  {
                    "type": "startTimer",
                    "id": "countdown",
                    "interval": 0.03,
                    "repeats": true,
                    "action": { "type": "increment", "key": "ticks", "amount": 1 }
                  }
                ],
                "willDeactivate": [
                  { "type": "setState", "key": "expired", "value": true }
                ]
              },
              "root": {
                "type": "vstack",
                "disabledWhen": "expired",
                "children": [
                  { "type": "text", "text": "{{$input.brand}} {{$input.car}}" },
                  { "type": "image", "url": "https://example.com/{{$input.car}}.jpg" },
                  { "type": "webView", "url": "https://example.com/deals" }
                ]
              }
            }
          },
          "root": {
            "type": "vstack",
            "children": [
              {
                "type": "picker",
                "label": "Car",
                "optionsBind": "cars",
                "placeholder": "Choose a car",
                "bind": "car"
              },
              {
                "type": "button",
                "label": "Inspect",
                "action": {
                  "type": "navigate",
                  "presentation": "push",
                  "destination": { "type": "screen", "screenId": "details" },
                  "data": { "fromState": ["brand", "car"] }
                }
              }
            ]
          }
        }
        """

        let doc = try AGUICoder.decode(json)
        let roundTripped = try AGUICoder.decode(try AGUICoder.encode(doc))
        XCTAssertEqual(doc, roundTripped)

        // Dynamic picker options from state
        let options = AGUIPickerOption.fromStateValues(doc.state["cars"]?.arrayValue ?? [])
        XCTAssertEqual(options.map(\.value), ["Civic", "Accord"])

        // Navigation push & modal resolution
        let sourceStore = AGUIStateStore(initialValues: doc.state)
        let nav = AGUINavigationController()
        let baseURL = try XCTUnwrap(URL(string: "https://example.com/apps/cars.json"))
        let ctx = AGUIActionExecutionContext(document: doc, sourceURL: baseURL, navigation: nav)

        sourceStore.execute(
            .navigate(
                presentation: .push,
                destination: .screen(screenId: "details"),
                data: AGUINavigationData(fromStateKeys: ["brand", "car"])
            ),
            context: ctx
        )
        XCTAssertEqual(nav.path.count, 1)
        let route = try XCTUnwrap(nav.path.first)
        guard case .document(let detailsDoc) = route.destination else {
            return XCTFail("Expected pushed embedded screen")
        }
        XCTAssertNotNil(detailsDoc.styles["card"], "Embedded screen must inherit parent styles")
        XCTAssertNil(detailsDoc.state["brand"], "Embedded screen must keep isolated state")

        // Remote payload navigates instantly with resolved relative URL and query/body params
        sourceStore.execute(
            .navigate(
                presentation: .modal,
                destination: .remotePayload(url: "thanks.json", method: .post, headers: nil, encoding: .jsonBody, title: "Thanks"),
                data: AGUINavigationData(fromStateKeys: ["brand"])
            ),
            context: ctx
        )
        if case .remotePayload(let req) = nav.presentedModal?.destination {
            XCTAssertEqual(try req.resolvedURL().absoluteString, "https://example.com/apps/thanks.json")
            XCTAssertEqual(req.parameters["brand"], .string("Honda"))
        } else {
            XCTFail("Expected modal remotePayload")
        }
        nav.dismiss()
        XCTAssertNil(nav.presentedModal)

        // Lifecycle activation, timer ticking, and automatic cancellation on deactivate
        let detailsStore = AGUIStateStore(initialValues: detailsDoc.state)
        detailsStore.activate(input: route.input, lifecycle: detailsDoc.lifecycle, context: ctx)
        XCTAssertEqual(detailsStore.interpolate("{{$input.brand}} {{$input.car}}"), "Honda Civic")

        try await Task.sleep(nanoseconds: 100_000_000)
        let ticksWhileActive = detailsStore["ticks"]?.intValue ?? 0
        XCTAssertGreaterThanOrEqual(ticksWhileActive, 1)

        detailsStore.deactivate(lifecycle: detailsDoc.lifecycle, context: ctx)
        XCTAssertEqual(detailsStore["expired"], .bool(true))
        XCTAssertTrue(detailsStore.activeTimerIDs.isEmpty)
    }

    @MainActor
    func testPhase2RemotePayloadLoaderStates() async throws {
        let mock = SamplesMockNetworkController()
        let loader = AGUIRemotePayloadLoader()
        let req = AGUINetworkRequest(url: "https://mock.agui.local/screen-d.json")

        mock.setResult(.failure(AGUINetworkError.httpError(statusCode: 502, responseBody: "Bad Gateway")))
        await loader.load(request: req, using: mock)
        if case .failed(let msg) = loader.state {
            XCTAssertTrue(msg.contains("502"))
        } else {
            XCTFail("Expected failed state")
        }

        let payload = """
        {
          "schemaVersion": "0.2",
          "id": "screen-d",
          "title": "Report Received",
          "root": { "type": "text", "text": "Thank you!" }
        }
        """
        mock.setResult(.success(AGUINetworkResponse(
            data: Data(payload.utf8),
            statusCode: 200,
            finalURL: URL(string: "https://mock.agui.local/screen-d.json")
        )))
        await loader.load(request: req, using: mock)
        if case .loaded(let doc, _) = loader.state {
            XCTAssertEqual(doc.id, "screen-d")
        } else {
            XCTFail("Expected loaded state")
        }
    }

    // MARK: - Phase 3: JavaScript Binder (JavaScriptCore) Tests

    func testPhase3JavaScriptFormValidationAndCascadingBinders() throws {
        let json = """
        {
          "schemaVersion": "0.2",
          "id": "js-form-mvp",
          "title": "Signup Form",
          "state": {
            "username": "",
            "email": "",
            "country": "",
            "canSubmit": false,
            "emailError": "",
            "submissionPayload": null
          },
          "bindings": [
            {
              "id": "validateForm",
              "type": "javascript",
              "inputs": ["username", "email", "country"],
              "script": "const u = (inputs.username || '').trim(); const e = (inputs.email || '').trim(); const c = (inputs.country || '').trim(); const emailOk = /^[^\\\\s@]+@[^\\\\s@]+\\\\.[^\\\\s@]+$/.test(e); const valid = u.length > 0 && emailOk && c.length > 0; return { state: { canSubmit: valid, emailError: e && !emailOk ? 'Invalid email' : '', submissionPayload: valid ? { username: u, email: e.toLowerCase(), country: c } : null } };"
            }
          ],
          "root": {
            "type": "button",
            "label": "Submit",
            "disabledWhen": "!canSubmit",
            "action": {
              "type": "javascript",
              "id": "submitForm",
              "inputs": ["submissionPayload"],
              "script": "return { actions: [{ type: 'custom', name: 'submit', payload: { submission: inputs.submissionPayload } }] };"
            }
          }
        }
        """

        let doc = try AGUICoder.decode(json)
        let roundTripped = try AGUICoder.decode(try AGUICoder.encode(doc))
        XCTAssertEqual(doc, roundTripped)

        let store = AGUIStateStore(initialValues: doc.state, bindings: doc.bindings)
        let registry = AGUIActionRegistry()
        var submittedEmail: String?
        registry.register("submit") { ctx in
            submittedEmail = ctx.payload["submission"]?.value(atPath: "email")?.stringValue
        }
        let ctx = AGUIActionExecutionContext(document: doc, registry: registry)

        store.activate(lifecycle: doc.lifecycle, context: ctx)
        XCTAssertEqual(store["canSubmit"], .bool(false))
        XCTAssertTrue(store.evaluateCondition("!canSubmit"))

        store.set("username", to: .string("alex"))
        store.set("email", to: .string("bad-email"))
        XCTAssertEqual(store["emailError"], .string("Invalid email"))
        XCTAssertEqual(store["canSubmit"], .bool(false))

        store.set("email", to: .string("Alex@Example.com"))
        store.set("country", to: .string("IT"))
        XCTAssertEqual(store["emailError"], .string(""))
        XCTAssertEqual(store["canSubmit"], .bool(true))
        XCTAssertEqual(store.value(forPath: "submissionPayload.country"), .string("IT"))

        if case .button(_, _, let actions, _) = doc.root.kind {
            store.execute(actions, context: ctx)
        } else {
            XCTFail("Expected button root")
        }
        XCTAssertEqual(submittedEmail, "alex@example.com")
    }

    @MainActor
    func testPhase3JavaScriptCountdownExpirationTriggersAutoPopAndIsolatesErrors() async throws {
        let nav = AGUINavigationController()
        nav.push(AGUINavigationRoute(destination: .error("details-placeholder")))
        XCTAssertEqual(nav.path.count, 1)

        let lifecycle = AGUILifecycle(
            willActivate: [
                .javascript(
                    id: "startOffers",
                    inputs: nil,
                    script: """
                    console.log("Opening car:", input.brand, input.car);
                    return {
                      state: {
                        carTitle: input.brand + " " + input.car,
                        secondsLeft: 2,
                        offersExpired: false
                      },
                      actions: [
                        {
                          type: "startTimer",
                          id: "offerCountdown",
                          interval: 0.03,
                          repeats: true,
                          action: { type: "increment", key: "secondsLeft", amount: -1 }
                        }
                      ]
                    };
                    """,
                    output: nil
                )
            ]
        )

        let expirationBinder = AGUIBinding.javascript(
            id: "watchCountdown",
            inputs: ["secondsLeft"],
            script: """
            if (inputs.secondsLeft <= 0 && !state.offersExpired) {
              return {
                state: {
                  offersExpired: true,
                  bannerText: "Offers are expired. You will be redirected to car selection shortly"
                },
                actions: [
                  { type: "cancelTimer", id: "offerCountdown" },
                  { type: "startTimer", id: "redirect", delay: 0.04, repeats: false, action: { type: "pop" } }
                ]
              };
            }
            return { state: { bannerText: "Offers expire in " + inputs.secondsLeft + "s" } };
            """,
            output: nil
        )

        let brokenBinder = AGUIBinding.javascript(
            id: "broken",
            inputs: ["secondsLeft"],
            script: "throw new Error('intentional');",
            output: "ignored"
        )

        let store = AGUIStateStore(
            initialValues: ["secondsLeft": .int(2), "offersExpired": .bool(false)],
            bindings: [brokenBinder, expirationBinder]
        )
        let ctx = AGUIActionExecutionContext(navigation: nav)

        store.activate(
            input: ["brand": .string("Honda"), "car": .string("Civic")],
            lifecycle: lifecycle,
            context: ctx
        )
        XCTAssertEqual(store["carTitle"], .string("Honda Civic"))
        XCTAssertTrue(store.javascriptLogs.contains { $0.level == .log && $0.message.contains("Opening car: Honda Civic") })
        XCTAssertTrue(store.javascriptLogs.contains { $0.level == .error && $0.message.contains("intentional") })

        try await Task.sleep(nanoseconds: 180_000_000)
        XCTAssertEqual(store["offersExpired"], .bool(true))
        XCTAssertEqual(
            store["bannerText"],
            .string("Offers are expired. You will be redirected to car selection shortly")
        )
        XCTAssertTrue(nav.path.isEmpty, "Expired countdown should have cancelled timer and popped after delay")

        // Verify infinite reactive cycle guard
        let aBinder = AGUIBinding.javascript(id: "a", inputs: ["x"], script: "return { state: { y: (inputs.x || 0) + 1 } };", output: nil)
        let bBinder = AGUIBinding.javascript(id: "b", inputs: ["y"], script: "return { state: { x: (inputs.y || 0) + 1 } };", output: nil)
        let cyclic = AGUIStateStore(initialValues: ["x": .int(0), "y": .int(0)], bindings: [aBinder, bBinder])
        cyclic.set("x", to: .int(1))
        XCTAssertTrue(cyclic.javascriptLogs.contains { $0.level == .warn && $0.message.contains("cycle") })
    }

    // MARK: - Phase 5: Portable Skill Examples & Car-Finder Stress Test Verification

    @MainActor
    func testPhase5SkillExamplesDecodeCleanlyAndPassCarFinderStressTest() throws {
        let testBundle = Bundle(for: AGUI_SamplesTests.self)
        let expectedNames = [
            "car-finder-app",
            "car-finder-report-received",
            "validated-form",
            "blind-car-finder-app",
            "blind-car-finder-report-received"
        ]

        var docs: [String: AGUIDocument] = [:]
        for name in expectedNames {
            let fileURL = try XCTUnwrap(
                testBundle.url(forResource: name, withExtension: "json"),
                "Missing test resource \(name).json in AGUI-SamplesTests bundle"
            )
            let doc = try AGUICoder.decode(try Data(contentsOf: fileURL))
            XCTAssertEqual(doc.schemaVersion, "0.2")
            assertZeroUnknowns(in: doc, fileName: "\(name).json")
            docs["\(name).json"] = doc
        }

        // Execute Car Finder Stress Test end-to-end via JavaScriptCore
        let app = try XCTUnwrap(docs["car-finder-app.json"])
        let screenDDoc = try XCTUnwrap(docs["car-finder-report-received.json"])

        // Screen A
        let storeA = AGUIStateStore(initialValues: app.state, bindings: app.bindings)
        storeA.activate(lifecycle: app.lifecycle)
        XCTAssertEqual(storeA["canSubmit"], .bool(false))
        storeA.set("selectedBrand", to: .string("Toyota"))
        XCTAssertEqual(storeA["availableCars"]?.arrayValue?.count, 10)
        storeA.set("selectedCar", to: .string("Camry"))
        XCTAssertEqual(storeA["canSubmit"], .bool(true))

        // Screen B
        let screenBDoc = try XCTUnwrap(app.makeScreenDocument(screenId: "carDetails"))
        let storeB = AGUIStateStore(initialValues: screenBDoc.state, bindings: screenBDoc.bindings)
        let nav = AGUINavigationController()
        nav.push(AGUINavigationRoute(destination: .document(screenBDoc)))
        let ctxB = AGUIActionExecutionContext(document: screenBDoc, navigation: nav)

        storeB.activate(
            input: ["brand": .string("Toyota"), "car": .string("Camry")],
            lifecycle: screenBDoc.lifecycle,
            context: ctxB
        )
        XCTAssertEqual(storeB["formattedTimer"], .string("01:00"))
        XCTAssertEqual(storeB["offersExpired"], .bool(false))
        XCTAssertTrue(storeB["carImageURL"]?.stringValue?.contains("cdn.imagin.studio") ?? false)
        XCTAssertTrue(storeB["carvanaURL"]?.stringValue?.contains("toyota-camry") ?? false)
        XCTAssertTrue(storeB["autotraderURL"]?.stringValue?.contains("toyota/camry") ?? false)

        storeB.set("secondsRemaining", to: .int(0))
        XCTAssertEqual(storeB["offersExpired"], .bool(true))
        XCTAssertFalse(storeB.activeTimerIDs.contains("offerCountdown"))
        XCTAssertTrue(storeB.activeTimerIDs.contains("redirectAfterExpiry"))
        storeB.deactivate(lifecycle: screenBDoc.lifecycle, context: ctxB)
        XCTAssertTrue(storeB.activeTimerIDs.isEmpty)

        // Screen C
        let screenCDoc = try XCTUnwrap(app.makeScreenDocument(screenId: "reportMissing"))
        let storeC = AGUIStateStore(initialValues: screenCDoc.state, bindings: screenCDoc.bindings)
        storeC.activate(lifecycle: screenCDoc.lifecycle)
        XCTAssertEqual(storeC["canSubmitReport"], .bool(false))
        storeC.set("reportBrand", to: .string("Honda"))
        storeC.set("missingCarName", to: .string("S2000"))
        XCTAssertEqual(storeC["canSubmitReport"], .bool(true))

        storeC.set("reportType", to: .string("brand"))
        XCTAssertEqual(storeC["canSubmitReport"], .bool(false))
        storeC.set("missingBrandName", to: .string("Porsche"))
        XCTAssertEqual(storeC["canSubmitReport"], .bool(true))

        // Screen D (remote confirmation)
        let storeD = AGUIStateStore(initialValues: screenDDoc.state, bindings: screenDDoc.bindings)
        storeD.activate(
            input: ["reportType": .string("car"), "brand": .string("Honda"), "car": .string("S2000")],
            lifecycle: screenDDoc.lifecycle
        )
        XCTAssertEqual(storeD["hasReportedCar"], .bool(true))
        XCTAssertTrue(storeD["thankYouBody"]?.stringValue?.contains("Honda S2000") ?? false)

        // Also execute the clean-room blind-generated Car Finder payloads end-to-end in JavaScriptCore
        let blindApp = try XCTUnwrap(docs["blind-car-finder-app.json"])
        let blindScreenD = try XCTUnwrap(docs["blind-car-finder-report-received.json"])

        let blindA = AGUIStateStore(initialValues: blindApp.state, bindings: blindApp.bindings)
        blindA.activate(lifecycle: blindApp.lifecycle)
        XCTAssertEqual(blindA["canSubmit"], .bool(false))
        blindA.set("selectedBrand", to: .string("BMW"))
        XCTAssertEqual(blindA["availableCars"]?.arrayValue?.count, 10)
        XCTAssertEqual(blindA["canSubmit"], .bool(false))
        blindA.set("selectedCar", to: .string("X5"))
        XCTAssertEqual(blindA["canSubmit"], .bool(true))
        XCTAssertFalse(blindA["selectedCarDetails"]?.objectValue?.isEmpty ?? true)

        let blindBDoc = try XCTUnwrap(blindApp.makeScreenDocument(screenId: "carDetails"))
        let blindB = AGUIStateStore(initialValues: blindBDoc.state, bindings: blindBDoc.bindings)
        let blindNav = AGUINavigationController()
        blindNav.push(AGUINavigationRoute(destination: .document(blindBDoc)))
        let blindCtxB = AGUIActionExecutionContext(document: blindBDoc, navigation: blindNav)
        blindB.activate(
            input: [
                "brand": .string("BMW"),
                "car": .string("X5"),
                "details": blindA["selectedCarDetails"] ?? .object([:])
            ],
            lifecycle: blindBDoc.lifecycle,
            context: blindCtxB
        )
        XCTAssertEqual(blindB["timerText"], .string("01:00"))
        XCTAssertEqual(blindB["offersExpired"], .bool(false))
        XCTAssertTrue(blindB["carImageURL"]?.stringValue?.contains("cdn.imagin.studio") ?? false)
        XCTAssertTrue(blindB["carvanaURL"]?.stringValue?.contains("bmw-x5") ?? false)
        XCTAssertTrue(blindB["autotraderURL"]?.stringValue?.contains("bmw/x5") ?? false)
        XCTAssertTrue(blindB.activeTimerIDs.contains("offerCountdown"))

        // Verify countdown expiration disables controls & arms 5s redirect
        blindB.set("secondsRemaining", to: .int(0))
        XCTAssertEqual(blindB["offersExpired"], .bool(true))
        XCTAssertFalse(blindB.activeTimerIDs.contains("offerCountdown"))
        XCTAssertTrue(blindB.activeTimerIDs.contains("expiredRedirect"))
        blindB.deactivate(lifecycle: blindBDoc.lifecycle, context: blindCtxB)
        XCTAssertTrue(blindB.activeTimerIDs.isEmpty)

        // Screen C validation (missing car & missing brand modes)
        let blindCDoc = try XCTUnwrap(blindApp.makeScreenDocument(screenId: "reportMissing"))
        let blindC = AGUIStateStore(initialValues: blindCDoc.state, bindings: blindCDoc.bindings)
        blindC.activate(lifecycle: blindCDoc.lifecycle)
        XCTAssertEqual(blindC["canSubmitReport"], .bool(false))
        blindC.set("selectedBrand", to: .string("Audi"))
        blindC.set("missingCarName", to: .string("RS6 Avant"))
        XCTAssertEqual(blindC["canSubmitReport"], .bool(true))

        blindC.set("reportType", to: .string("brand"))
        XCTAssertEqual(blindC["canSubmitReport"], .bool(false))
        blindC.set("missingBrandName", to: .string("Rivian"))
        XCTAssertEqual(blindC["canSubmitReport"], .bool(true))

        // Screen D remote confirmation
        let blindD = AGUIStateStore(initialValues: blindScreenD.state, bindings: blindScreenD.bindings)
        blindD.activate(
            input: ["reportType": .string("car"), "reportTypeLabel": .string("Missing Car"), "brand": .string("Audi"), "car": .string("RS6 Avant")],
            lifecycle: blindScreenD.lifecycle
        )
        XCTAssertEqual(blindD["hasCarName"], .bool(true))
        XCTAssertTrue(blindD["thankYouTitle"]?.stringValue?.contains("Audi RS6 Avant") ?? false)
        XCTAssertTrue(blindD["thankYouDetail"]?.stringValue?.contains("RS6 Avant") ?? false)
        XCTAssertTrue(blindD["thankYouDetail"]?.stringValue?.contains("Audi") ?? false)
    }

    private func assertZeroUnknowns(in document: AGUIDocument, fileName: String) {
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

private final class SamplesMockNetworkController: AGUINetworkControlling, @unchecked Sendable {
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

private final class SamplesTestLogCollector: @unchecked Sendable {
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

private final class SamplesTestURLProtocol: URLProtocol {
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
