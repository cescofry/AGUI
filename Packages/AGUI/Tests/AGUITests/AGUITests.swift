import XCTest
@testable import AGUI

final class AGUITests: XCTestCase {
    func testDocumentDecodeAndStyleResolution() throws {
        let json = """
        {
          "schemaVersion": "0.1",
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
          "schemaVersion": "0.1",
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
}
