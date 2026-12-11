import XCTest
@testable import AGUI

final class AGUIViewsTests: XCTestCase {
    func testUnknownNodesAndActionsDecodeGracefully() throws {
        let json = """
        {
          "schemaVersion": "0.2",
          "id": "future",
          "title": "Future App",
          "root": {
            "type": "vstack",
            "children": [
              { "type": "hologramChart", "data": [1, 2, 3] },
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
        XCTAssertEqual(children[0].kind, .unknown(type: "hologramChart"))
        if case .button(_, _, let actions, _) = children[1].kind {
            XCTAssertEqual(actions, [.unknown(type: "teleport")])
        } else {
            XCTFail("Expected button child")
        }
    }

    func testAllCatalogueViewsWebViewAndDynamicPickerRoundTrip() throws {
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
            "disabledWhen": "isFormLocked",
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
                "optionsBind": "dynamicSizes",
                "placeholder": "Choose size",
                "bind": "size",
                "pickerStyle": "menu"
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
                "type": "image",
                "url": "https://example.com/{{slug}}.png",
                "contentMode": "fill"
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
              },
              {
                "type": "webView",
                "url": "https://example.com/embed",
                "allowsBackForwardNavigationGestures": false
              }
            ]
          }
        }
        """

        let decoded = try AGUICoder.decode(json)
        XCTAssertEqual(decoded.root.disabledWhen, "isFormLocked")
        guard case .vstack(_, _, let children) = decoded.root.kind else {
            return XCTFail("Expected vstack root")
        }
        XCTAssertEqual(children.count, 10)
        XCTAssertEqual(children[0].disabledWhen, "isLocked")

        if case .textArea(let placeholder, let bind, let minHeight, let autocorrectionDisabled) = children[2].kind {
            XCTAssertEqual(placeholder, "Enter bio")
            XCTAssertEqual(bind, "bio")
            XCTAssertEqual(minHeight, 120)
            XCTAssertEqual(autocorrectionDisabled, false)
        } else {
            XCTFail("Expected textArea node from 'textarea' alias")
        }

        if case .picker(_, let options, let optionsBind, let placeholder, let bind, let pickerStyle) = children[3].kind {
            XCTAssertEqual(bind, "size")
            XCTAssertEqual(optionsBind, "dynamicSizes")
            XCTAssertEqual(placeholder, "Choose size")
            XCTAssertEqual(pickerStyle, .menu)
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

        if case .webView(let url, _, let gestures) = children[9].kind {
            XCTAssertEqual(url, "https://example.com/embed")
            XCTAssertEqual(gestures, false)
        } else {
            XCTFail("Expected webView node")
        }

        let encoded = try AGUICoder.encode(decoded)
        let roundTripped = try AGUICoder.decode(encoded)
        XCTAssertEqual(decoded, roundTripped)
    }

    func testDynamicPickerOptionConversionLinkResolverAndBase64Decoder() {
        let converted = AGUIPickerOption.fromStateValues([
            .string("Civic"),
            .int(2026),
            .object(["label": .string("CR-V Hybrid"), "value": .string("crv"), "systemImage": .string("leaf")]),
            .null
        ])
        XCTAssertEqual(converted, [
            AGUIPickerOption(label: "Civic", value: "Civic"),
            AGUIPickerOption(label: "2026", value: "2026"),
            AGUIPickerOption(label: "CR-V Hybrid", value: "crv", systemImage: "leaf")
        ])

        let store = AGUIStateStore(initialValues: ["slug": .string("swift")])
        let artifacts: [String: AGUIArtifact] = [
            "docs": AGUIArtifact(kind: .link, source: .url(url: "https://example.com/{{slug}}/docs"))
        ]
        XCTAssertEqual(
            AGUILinkResolver.resolveURL(url: "https://example.com/{{slug}}", artifactId: nil, artifacts: artifacts, store: store)?.absoluteString,
            "https://example.com/swift"
        )
        XCTAssertEqual(
            AGUILinkResolver.resolveURL(url: nil, artifactId: "docs", artifacts: artifacts, store: store)?.absoluteString,
            "https://example.com/swift/docs"
        )
        XCTAssertNil(
            AGUILinkResolver.resolveURL(url: "not a url", artifactId: "missing", artifacts: artifacts, store: store)
        )

        let pngHeader = Data([0x89, 0x50, 0x4E, 0x47])
        let b64 = pngHeader.base64EncodedString()
        XCTAssertEqual(AGUIArtifactDecoder.decodeBase64Data(b64), pngHeader)
        XCTAssertEqual(AGUIArtifactDecoder.decodeBase64Data("data:image/png;base64,\(b64)"), pngHeader)
    }
}
