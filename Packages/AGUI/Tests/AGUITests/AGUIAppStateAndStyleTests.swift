import XCTest
@testable import AGUI

final class AGUIPhase1FoundationTests: XCTestCase {
    func testSchemaV03DocumentDecodingAndRoundTrip() throws {
        let json = """
        {
          "schemaVersion": "0.3",
          "id": "foundation-demo",
          "title": "Foundation Demo",
          "navigationBarDisplayMode": "inline",
          "appState": {
            "favoritePlace": { "name": "Central Station", "address": "100 Main St" },
            "counter": 1
          },
          "persistedAppStateKeys": ["favoritePlace"],
          "styles": {
            "card": {
              "backgroundColor": "#FFFFFF",
              "cornerRadius": 14,
              "shadow": { "color": "#00000022", "radius": 10, "x": 0, "y": 4 }
            },
            "selectedCard": {
              "borderColor": "#111111",
              "borderWidth": 2
            },
            "avatar": {
              "width": 44,
              "height": 44,
              "clipShape": "circle",
              "backgroundColor": "{{avatarBg}}"
            },
            "fullBleed": {
              "ignoresSafeArea": ["top", "bottom"]
            }
          },
          "screens": {
            "secondary": {
              "title": "Secondary",
              "navigationBarDisplayMode": "hidden",
              "root": { "type": "text", "text": "{{$app.favoritePlace.name}}" }
            }
          },
          "root": {
            "type": "vstack",
            "style": "card",
            "styleWhen": [
              { "condition": "isSelected", "style": "selectedCard" },
              { "condition": "isHighlighted", "inlineStyle": { "opacity": 0.85 } }
            ],
            "onTap": { "type": "toggle", "key": "isSelected" },
            "children": [
              {
                "type": "textField",
                "placeholder": "Search",
                "bind": "query",
                "autoFocus": true,
                "clearButton": true,
                "onSubmit": [
                  { "type": "setAppState", "key": "lastQuery", "value": "submitted" }
                ]
              },
              {
                "type": "progressView",
                "label": "Loading",
                "valueBind": "progress",
                "total": 100,
                "progressStyle": "linear",
                "tint": "#F7C600"
              },
              {
                "type": "button",
                "label": "Clear Favorite",
                "action": { "type": "removeAppState", "key": "favoritePlace" }
              }
            ]
          }
        }
        """

        let doc = try AGUICoder.decode(json)
        XCTAssertEqual(doc.schemaVersion, "0.3")
        XCTAssertEqual(doc.navigationBarDisplayMode, .inline)
        XCTAssertEqual(doc.persistedAppStateKeys, ["favoritePlace"])
        XCTAssertEqual(doc.appState["counter"], .int(1))
        XCTAssertEqual(doc.styles["card"]?.shadow, AGUIShadow(color: "#00000022", radius: 10, x: 0, y: 4))
        XCTAssertEqual(doc.styles["avatar"]?.clipShape, .circle)
        XCTAssertEqual(doc.styles["fullBleed"]?.ignoresSafeArea, AGUIIgnoresSafeArea(edges: [.top, .bottom]))
        XCTAssertEqual(doc.root.onTap, [.toggle(key: "isSelected")])
        XCTAssertEqual(doc.root.styleWhen?.count, 2)

        let secondary = try XCTUnwrap(doc.makeScreenDocument(screenId: "secondary"))
        XCTAssertEqual(secondary.navigationBarDisplayMode, .hidden)
        XCTAssertEqual(secondary.persistedAppStateKeys, ["favoritePlace"])
        XCTAssertEqual(secondary.appState["counter"], .int(1))

        guard case .vstack(_, _, let children) = doc.root.kind else {
            return XCTFail("Expected vstack root")
        }
        if case .textField(_, _, _, _, _, _, _, _, _, let autoFocus, let clearButton, let onSubmit) = children[0].kind {
            XCTAssertEqual(autoFocus, true)
            XCTAssertEqual(clearButton, true)
            XCTAssertEqual(onSubmit, [.setAppState(key: "lastQuery", value: .string("submitted"))])
        } else {
            XCTFail("Expected textField child")
        }

        if case .progressView(let label, let value, let valueBind, let total, let style, let tint) = children[1].kind {
            XCTAssertEqual(label, "Loading")
            XCTAssertNil(value)
            XCTAssertEqual(valueBind, "progress")
            XCTAssertEqual(total, 100)
            XCTAssertEqual(style, .linear)
            XCTAssertEqual(tint, "#F7C600")
        } else {
            XCTFail("Expected progressView child")
        }

        let roundTripped = try AGUICoder.decode(try AGUICoder.encode(doc))
        XCTAssertEqual(doc, roundTripped)
    }

    func testConditionalStyleWhenAndInterpolatedStyleColors() throws {
        let doc = AGUIDocument(
            id: "style-test",
            title: "Style Test",
            styles: [
                "base": AGUIStyle(backgroundColor: "#EEEEEE", borderColor: "#CCCCCC", borderWidth: 1),
                "selected": AGUIStyle(backgroundColor: "{{accentHex}}", borderColor: "#111111", borderWidth: 2)
            ],
            root: AGUINode(
                kind: .text(text: "Item", lineLimit: nil, multilineAlignment: nil),
                style: "base",
                styleWhen: [
                    AGUIConditionalStyle(condition: "isSelected", style: "selected"),
                    AGUIConditionalStyle(condition: "isDimmed", inlineStyle: AGUIStyle(opacity: 0.5))
                ]
            )
        )

        let store = AGUIStateStore(initialValues: [
            "isSelected": .bool(false),
            "isDimmed": .bool(false),
            "accentHex": .string("#FFD000")
        ])

        let unselectedStyle = doc.resolvedStyle(for: doc.root, store: store)
        XCTAssertEqual(unselectedStyle.backgroundColor, "#EEEEEE")
        XCTAssertEqual(unselectedStyle.borderWidth, 1)
        XCTAssertNil(unselectedStyle.opacity)

        store.set("isSelected", to: .bool(true))
        store.set("isDimmed", to: .bool(true))
        let selectedStyle = doc.resolvedStyle(for: doc.root, store: store)
        XCTAssertEqual(selectedStyle.backgroundColor, "#FFD000")
        XCTAssertEqual(selectedStyle.borderColor, "#111111")
        XCTAssertEqual(selectedStyle.borderWidth, 2)
        XCTAssertEqual(selectedStyle.opacity, 0.5)
    }

    func testIgnoresSafeAreaDecodesBoolSingleEdgeAndArray() throws {
        let boolTrue = try JSONDecoder().decode(AGUIIgnoresSafeArea.self, from: Data("true".utf8))
        XCTAssertEqual(boolTrue.edges, [.all])

        let boolFalse = try JSONDecoder().decode(AGUIIgnoresSafeArea.self, from: Data("false".utf8))
        XCTAssertEqual(boolFalse.edges, [])

        let single = try JSONDecoder().decode(AGUIIgnoresSafeArea.self, from: Data("\"bottom\"".utf8))
        XCTAssertEqual(single.edges, [.bottom])

        let array = try JSONDecoder().decode(AGUIIgnoresSafeArea.self, from: Data("[\"top\", \"horizontal\"]".utf8))
        XCTAssertEqual(array.edges, [.top, .horizontal])
    }

    func testSharedAppStatePropagatesAcrossScreensAndTriggersBindings() {
        let sharedApp = AGUIAppStateStore(
            appId: "multi-screen-app",
            initialValues: [
                "home": .object(["label": .string("Not set")]),
                "work": .object(["label": .string("Not set")]),
                "tripsCount": .int(0)
            ]
        )

        let homeBinding = AGUIBinding.javascript(
            id: "syncHomeBanner",
            inputs: ["$app.home"],
            script: """
            const h = inputs["$app.home"];
            return h && h.label ? ("Home: " + h.label) : "Add home";
            """,
            output: "homeBanner"
        )
        let workBinding = AGUIBinding.javascript(
            id: "syncWorkBanner",
            inputs: ["$app.work"],
            script: """
            return "Work changed";
            """,
            output: "workNotice"
        )

        let screenA = AGUIStateStore(
            initialValues: ["homeBanner": .string(""), "workNotice": .string("initial")],
            bindings: [homeBinding, workBinding],
            appState: sharedApp
        )
        let screenB = AGUIStateStore(
            initialValues: [:],
            bindings: [],
            appState: sharedApp
        )

        screenA.activate(lifecycle: nil)
        XCTAssertEqual(screenA["homeBanner"], .string("Home: Not set"))
        // Reset workNotice to verify mutating $app.home does NOT spuriously fire $app.work bindings
        screenA.set("workNotice", to: .string("untouched"))

        // Mutate from Screen B via setAppState action
        screenB.execute(.setAppState(
            key: "home",
            value: .object(["label": .string("42 Market St")])
        ))

        XCTAssertEqual(screenA.interpolate("{{$app.home.label}}"), "42 Market St")
        XCTAssertEqual(screenA["homeBanner"], .string("Home: 42 Market St"))
        XCTAssertEqual(screenA["workNotice"], .string("untouched"), "Changing $app.home should not trigger unrelated $app.work binding")

        // Mutate via $app.* prefix on setState, increment, and JavaScript appState return
        screenB.execute(.increment(key: "$app.tripsCount", amount: .int(2)))
        XCTAssertEqual(screenA.value(forPath: "$app.tripsCount"), .int(2))

        screenB.execute(.javascript(
            id: "saveWorkFromJS",
            inputs: nil,
            script: """
            const prev = (state.$app && state.$app.tripsCount) || 0;
            return {
              appState: {
                work: { label: "100 Tech Way" },
                tripsCount: prev + 1
              }
            };
            """,
            output: nil
        ))

        XCTAssertEqual(screenA.interpolate("{{$app.work.label}}"), "100 Tech Way")
        XCTAssertEqual(screenA.value(forPath: "$app.tripsCount"), .int(3))
        XCTAssertEqual(screenA["workNotice"], .string("Work changed"))

        // Removing an app state key clears it across screens
        screenB.execute(.removeAppState(key: "home"))
        XCTAssertNil(screenA.value(forPath: "$app.home"))
        XCTAssertEqual(screenA["homeBanner"], .string("Add home"))
    }

    func testPersistedAppStateIsStrictlyIsolatedPerMiniApp() throws {
        let suiteName = "com.agui.tests.appstate.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let appA1 = AGUIAppStateStore(
            appId: "mini-app-alpha",
            initialValues: [
                "savedPlace": .string("Default A"),
                "ephemeral": .string("Temp A")
            ],
            persistedKeys: ["savedPlace"],
            userDefaults: defaults
        )
        let appB1 = AGUIAppStateStore(
            appId: "mini-app-beta",
            initialValues: [
                "savedPlace": .string("Default B")
            ],
            persistedKeys: ["savedPlace"],
            userDefaults: defaults
        )

        appA1.set("savedPlace", to: .string("Persisted A"))
        appA1.set("ephemeral", to: .string("Changed Temp A"))
        appB1.set("savedPlace", to: .string("Persisted B"))

        // Re-instantiate both stores against the same UserDefaults suite
        let appA2 = AGUIAppStateStore(
            appId: "mini-app-alpha",
            initialValues: [
                "savedPlace": .string("Default A"),
                "ephemeral": .string("Temp A")
            ],
            persistedKeys: ["savedPlace"],
            userDefaults: defaults
        )
        let appB2 = AGUIAppStateStore(
            appId: "mini-app-beta",
            initialValues: [
                "savedPlace": .string("Default B")
            ],
            persistedKeys: ["savedPlace"],
            userDefaults: defaults
        )

        XCTAssertEqual(appA2["savedPlace"], .string("Persisted A"))
        XCTAssertEqual(appA2["ephemeral"], .string("Temp A"), "Non-persisted keys must not survive relaunch")
        XCTAssertEqual(appB2["savedPlace"], .string("Persisted B"), "Persisted keys must stay isolated per mini-app ID")

        appA2.reset(clearPersisted: true)
        XCTAssertEqual(appA2["savedPlace"], .string("Default A"))
        XCTAssertEqual(appB2["savedPlace"], .string("Persisted B"))
    }
}
