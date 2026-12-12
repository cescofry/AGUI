import XCTest
@testable import AGUI

final class AGUIPhase5DrawerAndMotionTests: XCTestCase {
    func testDrawerScreenSlotOverlayAnimationAndMatchedGeometryRoundTrip() throws {
        let json = """
        {
          "schemaVersion": "0.3",
          "id": "motion-phase5",
          "title": "Motion & Drawer",
          "screens": {
            "search": {
              "title": "Search",
              "overlayOptions": {
                "backdropDimming": 0.4,
                "dismissOnBackdropTap": true,
                "transition": "scale",
                "animation": { "type": "spring", "duration": 0.35, "bounce": 0.15 }
              },
              "root": {
                "type": "textField",
                "placeholder": "Search",
                "bind": "q",
                "transitionId": "heroInput"
              }
            },
            "stepOne": {
              "title": "Step 1",
              "root": { "type": "text", "text": "Inside Slot" }
            }
          },
          "root": {
            "type": "drawer",
            "detents": ["small", "medium", 0.72, "large"],
            "detentBind": "sheetDetent",
            "isPresentedBind": "showSheet",
            "dismissible": true,
            "dragIndicator": true,
            "interactiveBackground": true,
            "cornerRadius": 24,
            "backgroundColor": "#FFFFFF",
            "background": {
              "type": "vstack",
              "matchedGeometryId": "heroInput",
              "transition": "moveBottom",
              "animation": "snappy",
              "onTap": {
                "type": "animate",
                "animation": "spring",
                "action": {
                  "type": "navigate",
                  "presentation": "overlay",
                  "destination": { "type": "screen", "screenId": "search" }
                }
              },
              "children": [
                { "type": "text", "text": "Tap" }
              ]
            },
            "footer": {
              "type": "button",
              "label": "Confirm",
              "action": { "type": "pop" }
            },
            "children": [
              {
                "type": "screenSlot",
                "screenId": "stepOne",
                "screenIdBind": "activeStep",
                "data": { "static": { "origin": "drawer" } }
              }
            ]
          }
        }
        """

        let doc = try AGUICoder.decode(json)
        let searchDoc = try XCTUnwrap(doc.makeScreenDocument(screenId: "search"))
        XCTAssertEqual(searchDoc.overlayOptions?.backdropDimming, 0.4)
        XCTAssertEqual(searchDoc.overlayOptions?.dismissOnBackdropTap, true)
        XCTAssertEqual(searchDoc.overlayOptions?.transition, AGUITransition(type: .scale))
        XCTAssertEqual(searchDoc.root.matchedGeometryId, "heroInput")
        XCTAssertEqual(searchDoc.root.collectMatchedGeometryIDs(), Set(["heroInput"]))
        XCTAssertEqual(doc.root.collectMatchedGeometryIDs(), Set(["heroInput"]))

        guard case .drawer(
            let detents,
            let detentBind,
            let isPresentedBind,
            let dismissible,
            let dragIndicator,
            let interactiveBackground,
            let cornerRadius,
            let backgroundColor,
            let background,
            let footer,
            let children
        ) = doc.root.kind else {
            return XCTFail("Expected drawer root")
        }
        XCTAssertEqual(detents?.count, 4)
        XCTAssertEqual(detentBind, "sheetDetent")
        XCTAssertEqual(isPresentedBind, "showSheet")
        XCTAssertEqual(dismissible, true)
        XCTAssertEqual(dragIndicator, true)
        XCTAssertEqual(interactiveBackground, true)
        XCTAssertEqual(cornerRadius, 24)
        XCTAssertEqual(backgroundColor, "#FFFFFF")
        XCTAssertEqual(background?.transition, AGUITransition(type: .moveBottom))
        XCTAssertEqual(background?.animation, AGUIAnimation(type: .snappy))
        XCTAssertNotNil(footer)

        if case .screenSlot(let screenId, let screenIdBind, let data) = children.first?.kind {
            XCTAssertEqual(screenId, "stepOne")
            XCTAssertEqual(screenIdBind, "activeStep")
            XCTAssertEqual(data?.staticValues["origin"], .string("drawer"))
        } else {
            XCTFail("Expected screenSlot child")
        }

        let roundTripped = try AGUICoder.decode(try AGUICoder.encode(doc))
        XCTAssertEqual(doc, roundTripped)
    }

    func testDrawerDetentResolutionAndDismissHeuristic() {
        let detents: [AGUIDrawerDetent] = [.large, .small, .fraction(0.6)]
        let sorted = AGUIDrawerDetentResolver.sortedDetents(detents)
        XCTAssertEqual(sorted, [.small, .fraction(0.6), .large])

        XCTAssertEqual(AGUIDrawerDetentResolver.nearestDetent(forFraction: 0.22, in: detents), .small)
        XCTAssertEqual(AGUIDrawerDetentResolver.nearestDetent(forFraction: 0.58, in: detents), .fraction(0.6))
        XCTAssertEqual(AGUIDrawerDetentResolver.nearestDetent(forFraction: 0.80, in: detents), .large)

        XCTAssertFalse(AGUIDrawerDetentResolver.shouldDismiss(predictedFraction: 0.05, in: detents, dismissible: false))
        XCTAssertTrue(AGUIDrawerDetentResolver.shouldDismiss(predictedFraction: 0.08, in: detents, dismissible: true))
        XCTAssertFalse(AGUIDrawerDetentResolver.shouldDismiss(predictedFraction: 0.24, in: detents, dismissible: true))

        XCTAssertEqual(AGUIDrawerDetent.fromStateValue(.string("collapsed")), .small)
        XCTAssertEqual(AGUIDrawerDetent.fromStateValue(.string("half")), .medium)
        XCTAssertEqual(AGUIDrawerDetent.fromStateValue(.string("expanded")), .large)
        XCTAssertEqual(AGUIDrawerDetent.fromStateValue(.double(0.42)), .fraction(0.42))

        // Directional & velocity-aware detent stepping
        let standardDetents: [AGUIDrawerDetent] = [.small, .medium, .large]
        // Brisk upward flick from medium (0.50 -> 0.57 actual, 0.64 predicted) reliably advances to large
        XCTAssertEqual(
            AGUIDrawerDetentResolver.resolveTargetDetent(
                current: .medium,
                actualFraction: 0.57,
                predictedFraction: 0.64,
                in: standardDetents
            ),
            .large
        )
        // Brisk downward flick from medium (0.50 -> 0.43 actual, 0.37 predicted) reliably steps down to small
        XCTAssertEqual(
            AGUIDrawerDetentResolver.resolveTargetDetent(
                current: .medium,
                actualFraction: 0.43,
                predictedFraction: 0.37,
                in: standardDetents
            ),
            .small
        )
        // Large fast upward swipe from small can jump directly to large
        XCTAssertEqual(
            AGUIDrawerDetentResolver.resolveTargetDetent(
                current: .small,
                actualFraction: 0.52,
                predictedFraction: 0.84,
                in: standardDetents
            ),
            .large
        )
        // Tiny accidental wiggle stays at current detent
        XCTAssertEqual(
            AGUIDrawerDetentResolver.resolveTargetDetent(
                current: .medium,
                actualFraction: 0.52,
                predictedFraction: 0.53,
                in: standardDetents
            ),
            .medium
        )
    }

    @MainActor
    func testOverlayStackNavigationPushDismissPopToRootAndAnimateAction() {
        let overlayScreen = AGUIScreen(
            title: "Overlay",
            overlayOptions: AGUIOverlayOptions(backdropDimming: 0.5, dismissOnBackdropTap: true),
            root: AGUINode(kind: .text(text: "Overlay", lineLimit: nil, multilineAlignment: nil))
        )
        let detailScreen = AGUIScreen(
            title: "Detail",
            root: AGUINode(kind: .text(text: "Detail", lineLimit: nil, multilineAlignment: nil))
        )
        let doc = AGUIDocument(
            id: "overlay-nav",
            title: "Home",
            screens: ["overlay": overlayScreen, "detail": detailScreen],
            root: AGUINode(kind: .text(text: "Home", lineLimit: nil, multilineAlignment: nil))
        )

        let nav = AGUINavigationController()
        let store = AGUIStateStore(initialValues: ["expanded": .bool(false)])
        let ctx = AGUIActionExecutionContext(document: doc, navigation: nav)

        // Present overlay inside animate action
        store.execute(
            .animate(
                animation: AGUIAnimation(type: .spring),
                actions: [
                    .setState(key: "expanded", value: .bool(true)),
                    .navigate(presentation: .overlay, destination: .screen(screenId: "overlay"), data: nil)
                ]
            ),
            context: ctx
        )
        XCTAssertEqual(store["expanded"], .bool(true))
        XCTAssertEqual(nav.overlayStack.count, 1)

        // Pushing a screen from an overlay clears the overlay so the pushed destination is visible
        store.execute(
            .navigate(presentation: .push, destination: .screen(screenId: "detail"), data: nil),
            context: ctx
        )
        XCTAssertTrue(nav.overlayStack.isEmpty)
        XCTAssertEqual(nav.path.count, 1)

        // Presenting an overlay on top of a pushed screen, then popToRoot clears BOTH
        store.execute(
            .navigate(presentation: .overlay, destination: .screen(screenId: "overlay"), data: nil),
            context: ctx
        )
        XCTAssertEqual(nav.overlayStack.count, 1)
        XCTAssertEqual(nav.path.count, 1)

        store.execute(.popToRoot, context: ctx)
        XCTAssertTrue(nav.overlayStack.isEmpty)
        XCTAssertTrue(nav.path.isEmpty)
    }

    @MainActor
    func testAnimateActionExecutesNestedStateMutationAndBindings() {
        let store = AGUIStateStore(
            initialValues: ["score": .int(5), "isHigh": .bool(true)],
            bindings: [
                .javascript(
                    id: "check-high",
                    inputs: ["score"],
                    script: "return Number(inputs.score) >= 4;",
                    output: "isHigh"
                )
            ]
        )
        store.activate(lifecycle: nil)
        XCTAssertEqual(store["isHigh"], .bool(true))

        let animateAction = AGUIAction.animate(
            animation: AGUIAnimation(type: .snappy),
            actions: [.setState(key: "score", value: .int(2))]
        )
        store.execute(animateAction)
        XCTAssertEqual(store["score"], .int(2))
        XCTAssertEqual(store["isHigh"], .bool(false))
    }
}
