import XCTest
@testable import AGUI

final class AGUIValueAndStyleTests: XCTestCase {
    func testDocumentDecodeStylePrecedenceAndHexColors() throws {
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
        XCTAssertEqual(document.schemaVersion, "0.2")
        XCTAssertEqual(document.id, "demo")
        XCTAssertEqual(document.state["count"], .int(2))
        XCTAssertEqual(document.state["active"], .bool(true))

        let resolved = document.resolvedStyle(for: document.root)
        XCTAssertEqual(resolved.font, .title)
        XCTAssertEqual(resolved.foregroundColor, "#112233")
        XCTAssertEqual(resolved.padding, AGUIPadding(all: 12))
        XCTAssertEqual(resolved.cornerRadius, 8)

        // 3-digit #RGB, 6-digit #RRGGBB, and 8-digit #RRGGBBAA hex parsing
        let rgb3 = try XCTUnwrap(AGUIColorParser.parseHex("#F80"))
        XCTAssertEqual(rgb3.red, 1.0, accuracy: 0.001)
        XCTAssertEqual(rgb3.green, 8.0 / 15.0, accuracy: 0.001)
        XCTAssertEqual(rgb3.blue, 0.0, accuracy: 0.001)
        XCTAssertEqual(rgb3.alpha, 1.0, accuracy: 0.001)

        let rgb6 = try XCTUnwrap(AGUIColorParser.parseHex("#FF8000"))
        XCTAssertEqual(rgb6.red, 1.0, accuracy: 0.001)
        XCTAssertEqual(rgb6.green, 128.0 / 255.0, accuracy: 0.001)
        XCTAssertEqual(rgb6.blue, 0.0, accuracy: 0.001)

        let rgba8 = try XCTUnwrap(AGUIColorParser.parseHex("#0000FF80"))
        XCTAssertEqual(rgba8.blue, 1.0, accuracy: 0.001)
        XCTAssertEqual(rgba8.alpha, 128.0 / 255.0, accuracy: 0.001)

        XCTAssertNil(AGUIColorParser.parseHex("not-a-hex"))
        XCTAssertNil(AGUIColorParser.parseHex("#1234"))
    }

    func testStructuredAGUIValueCodableAndPathLookup() throws {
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

        let encoded = try decoded.jsonData(sortedKeys: true)
        let roundTripped = try JSONDecoder().decode(AGUIValue.self, from: encoded)
        XCTAssertEqual(decoded, roundTripped)
    }

    func testStateStoreInterpolationConditionsDotPathsAndActions() {
        let store = AGUIStateStore(initialValues: [
            "count": .int(0),
            "enabled": .bool(false),
            "name": .string("AGUI"),
            "submission": .object([
                "brand": .string("Toyota"),
                "model": .string("GR86"),
                "isValid": .bool(true)
            ]),
            "cars": .array([.string("Corolla"), .string("GR86")]),
            "emptyList": .array([]),
            "nothing": .null
        ])

        XCTAssertEqual(store.interpolate("Hello {{name}}: {{count}}"), "Hello AGUI: 0")
        XCTAssertEqual(store.interpolate("Missing {{unknown}}"), "Missing {{unknown}}")
        XCTAssertEqual(
            store.interpolate("Selected: {{submission.brand}} {{submission.model}} (#2={{cars.1}})"),
            "Selected: Toyota GR86 (#2=GR86)"
        )

        XCTAssertTrue(store.evaluateCondition("submission.isValid"))
        XCTAssertFalse(store.evaluateCondition("!submission.isValid"))
        XCTAssertTrue(store.evaluateCondition("cars"))
        XCTAssertFalse(store.evaluateCondition("emptyList"))
        XCTAssertTrue(store.evaluateCondition("!nothing"))

        store.execute(.increment(key: "count", amount: .int(3)))
        store.execute(.toggle(key: "enabled"))
        XCTAssertEqual(store["count"], .int(3))
        XCTAssertEqual(store["enabled"], .bool(true))

        store.merge(["status": .string("Ready"), "emptyList": .array([.string("Supra")])])
        XCTAssertEqual(store["status"], .string("Ready"))
        XCTAssertTrue(store.evaluateCondition("emptyList"))

        store.execute(.resetState)
        XCTAssertEqual(store["count"], .int(0))
        XCTAssertEqual(store["enabled"], .bool(false))
    }

    func testTwoWayBindingsAndDateCodec() throws {
        let store = AGUIStateStore(initialValues: [
            "flag": .bool(false),
            "name": .string("Initial"),
            "nullableName": .null,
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

        let nullFallback = store.stringBinding(for: "nullableName", default: "Fallback")
        XCTAssertEqual(nullFallback.wrappedValue, "Fallback")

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
}
