import XCTest
@testable import AGUI

final class AGUIJavaScriptTests: XCTestCase {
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

        let roundTripped = try AGUICoder.decode(try AGUICoder.encode(doc))
        XCTAssertEqual(doc, roundTripped)
    }

    func testFormValidationMVPAndOutputShorthandEdgeCases() {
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
        let nullOutput = AGUIBinding.javascript(
            id: "nullableOutput",
            inputs: ["username"],
            script: "return inputs.username ? { tag: inputs.username } : null;",
            output: "nullableResult"
        )
        let noopOutput = AGUIBinding.javascript(
            id: "noopOutput",
            inputs: ["username"],
            script: "if (!inputs.username) { return; } return ['a', inputs.username];",
            output: "listResult"
        )

        let store = AGUIStateStore(
            initialValues: [
                "username": .string(""),
                "email": .string(""),
                "country": .string(""),
                "canSubmit": .bool(false),
                "listResult": .array([.string("initial")])
            ],
            bindings: [binding, nullOutput, noopOutput]
        )

        store.activate(lifecycle: nil)
        XCTAssertEqual(store["canSubmit"], .bool(false))
        XCTAssertEqual(store["nullableResult"], .null)
        XCTAssertEqual(store["listResult"], .array([.string("initial")]), "Returning undefined should be a no-op")

        store.set("username", to: .string("francesco"))
        XCTAssertEqual(store["nullableResult"], .object(["tag": .string("francesco")]))
        XCTAssertEqual(store["listResult"], .array([.string("a"), .string("francesco")]))

        store.set("email", to: .string("not-an-email"))
        XCTAssertEqual(store["emailError"], .string("Invalid email"))
        XCTAssertEqual(store["canSubmit"], .bool(false))

        store.set("email", to: .string("Francesco@Example.com"))
        store.set("country", to: .string("US"))
        XCTAssertEqual(store["canSubmit"], .bool(true))
        XCTAssertEqual(store["emailError"], .string(""))
        XCTAssertEqual(store.value(forPath: "submissionPayload.email"), .string("francesco@example.com"))
    }

    func testCascadingBindingsAndActionEmission() {
        let catalogBinding = AGUIBinding.javascript(
            id: "modelsForBrand",
            inputs: ["brand"],
            script: """
            const catalog = { Honda: ["Civic", "Accord"], Toyota: ["Corolla", "GR86"] };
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
            initialValues: ["brand": .string(""), "car": .string(""), "availableCars": .array([]), "canSubmit": .bool(false)],
            bindings: [catalogBinding, submitBinding]
        )
        store.activate(lifecycle: nil)
        store.set("brand", to: .string("Honda"))
        XCTAssertEqual(store["availableCars"], .array([.string("Civic"), .string("Accord")]))
        XCTAssertEqual(store["canSubmit"], .bool(false))

        store.set("car", to: .string("Civic"))
        XCTAssertEqual(store["canSubmit"], .bool(true))

        store.set("brand", to: .string("Toyota"))
        XCTAssertEqual(store["car"], .string(""))
        XCTAssertEqual(store["canSubmit"], .bool(false))

        let nav = AGUINavigationController()
        let registry = AGUIActionRegistry()
        var tracked: String?
        registry.register("track") { ctx in tracked = ctx.payload["brand"]?.stringValue }
        let ctx = AGUIActionExecutionContext(registry: registry, navigation: nav)

        store.execute(
            .javascript(
                id: "emitCustomAndNav",
                inputs: ["brand"],
                script: """
                console.log("Tracking:", inputs.brand);
                return {
                  actions: [
                    { type: "custom", name: "track", payload: { brand: inputs.brand } },
                    { type: "navigate", presentation: "push", destination: { type: "webView", url: "https://example.com/" + inputs.brand, title: "Deals" } }
                  ]
                };
                """,
                output: nil
            ),
            context: ctx
        )
        XCTAssertEqual(tracked, "Toyota")
        XCTAssertEqual(nav.path.count, 1)
        XCTAssertTrue(store.javascriptLogs.contains { $0.level == .log && $0.message.contains("Tracking: Toyota") })
    }

    @MainActor
    func testCountdownExpirationTriggersAutoPopErrorIsolationAndCycleGuard() async throws {
        let nav = AGUINavigationController()
        nav.push(AGUINavigationRoute(destination: .error("details")))

        let lifecycle = AGUILifecycle(
            willActivate: [
                .javascript(
                    id: "startOffers",
                    inputs: nil,
                    script: """
                    return {
                      state: { secondsLeft: 2, offersExpired: false },
                      actions: [{ type: "startTimer", id: "offerCountdown", interval: 0.03, repeats: true, action: { type: "increment", key: "secondsLeft", amount: -1 } }]
                    };
                    """,
                    output: nil
                )
            ]
        )
        let brokenSyntax = AGUIBinding.javascript(id: "badSyntax", inputs: ["secondsLeft"], script: "return {{{;", output: "ignored")
        let expirationBinder = AGUIBinding.javascript(
            id: "watchCountdown",
            inputs: ["secondsLeft"],
            script: """
            if (inputs.secondsLeft <= 0 && !state.offersExpired) {
              return {
                state: { offersExpired: true },
                actions: [
                  { type: "cancelTimer", id: "offerCountdown" },
                  { type: "startTimer", id: "redirect", delay: 0.04, repeats: false, action: { type: "pop" } }
                ]
              };
            }
            """,
            output: nil
        )

        let store = AGUIStateStore(initialValues: ["secondsLeft": .int(2), "offersExpired": .bool(false)], bindings: [brokenSyntax, expirationBinder])
        let ctx = AGUIActionExecutionContext(navigation: nav)
        store.activate(lifecycle: lifecycle, context: ctx)
        XCTAssertTrue(store.javascriptLogs.contains { $0.level == .error })

        try await Task.sleep(nanoseconds: 180_000_000)
        XCTAssertEqual(store["offersExpired"], .bool(true))
        XCTAssertTrue(nav.path.isEmpty)

        // Mutual cycle protection
        let ping = AGUIBinding.javascript(id: "ping", inputs: ["a"], script: "return { state: { b: (inputs.a || 0) + 1 } };", output: nil)
        let pong = AGUIBinding.javascript(id: "pong", inputs: ["b"], script: "return { state: { a: (inputs.b || 0) + 1 } };", output: nil)
        let cyclic = AGUIStateStore(initialValues: ["a": .int(0), "b": .int(0)], bindings: [ping, pong])
        cyclic.set("a", to: .int(1))
        XCTAssertTrue(cyclic.javascriptLogs.contains { $0.level == .warn && $0.message.contains("cycle") })
    }
}
