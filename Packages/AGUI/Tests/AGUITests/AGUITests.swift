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
}
