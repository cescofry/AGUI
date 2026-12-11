import XCTest
import AGUI
@testable import AGUI_Samples

final class AGUI_SamplesTests: XCTestCase {

    // MARK: - AGUI Core Schema & Styling Tests

    func testDecodeAndEncodeRoundTrip() throws {
        let json = """
        {
          "schemaVersion": "0.1",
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
        XCTAssertEqual(decoded.schemaVersion, "0.1")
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
        if case .button(_, _, let actions, _, _) = children[1].kind {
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
        XCTAssertEqual(showcase.document.id, "agui-v0.1-showcase")
        XCTAssertEqual(showcase.document.schemaVersion, "0.1")

        let badge = try XCTUnwrap(showcase.document.artifacts["embeddedBadge"])
        if case .base64(let rawData) = badge.source {
            let decoded = try XCTUnwrap(AGUIArtifactDecoder.decodeBase64Data(rawData))
            XCTAssertTrue(decoded.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        } else {
            XCTFail("Expected base64 image artifact for embeddedBadge")
        }

        // Verify the showcase exercises all newly implemented catalogue views without any unknown nodes.
        var allKinds: [AGUINodeKind] = []
        func collect(_ node: AGUINode) {
            allKinds.append(node.kind)
            switch node.kind {
            case .vstack(_, _, let children),
                 .hstack(_, _, let children),
                 .zstack(_, let children),
                 .scroll(_, _, let children):
                children.forEach(collect)
            default:
                break
            }
        }
        collect(showcase.document.root)

        XCTAssertFalse(allKinds.contains { if case .unknown = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .toggle = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .textField = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .textArea = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .picker = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .datePicker = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .slider = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .link = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .map = $0 { return true }; return false })
    }

    func testNewViewsCodableBindingsAndLinkResolution() throws {
        let json = """
        {
          "schemaVersion": "0.1",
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
          "schemaVersion": "0.1",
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
}
