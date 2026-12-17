import XCTest
@testable import AGUI

final class AGUIShellsTabsAndRemoteTests: XCTestCase {
    // MARK: - Skeleton, Tabs, RemoteSlot & Shell Decoding

    func testDecodeSkeletonTabsRemoteSlotAndShellVariantsRoundTrip() throws {
        let json = """
        {
          "schemaVersion": "0.4",
          "id": "v04-shells-tabs",
          "title": "Shells & Tabs",
          "styles": {
            "card": { "padding": 12, "cornerRadius": 10 }
          },
          "screens": {
            "homeShell": {
              "title": "Loading…",
              "root": {
                "type": "vstack",
                "children": [
                  { "type": "skeleton", "shape": "circle", "width": 40, "height": 40 },
                  { "type": "shimmer", "shape": "lines", "lines": 3, "lineSpacing": 6 },
                  { "type": "skeleton", "shape": "capsule", "height": 36 }
                ]
              }
            }
          },
          "root": {
            "type": "tabs",
            "selectionBind": "activeTab",
            "tabs": [
              {
                "id": "feed",
                "title": "Feed",
                "systemImage": "list.bullet",
                "badgeBind": "unreadCount",
                "url": "https://api.example.com/tabs/feed",
                "shell": "homeShell",
                "cacheBlockId": "feedTab"
              },
              {
                "id": "slotDemo",
                "title": "Slots",
                "systemImage": "square.grid.2x2",
                "node": {
                  "type": "screenSlot",
                  "url": "https://api.example.com/slots/widget",
                  "shell": {
                    "type": "skeleton",
                    "shape": "rect",
                    "height": 80,
                    "cornerRadius": 12
                  },
                  "cacheBlockId": "widgetSlot"
                }
              }
            ]
          }
        }
        """

        let decoded = try AGUICoder.decode(json)
        guard case .tabs(let selectionBind, let tabs) = decoded.root.kind else {
            return XCTFail("Expected .tabs root node")
        }
        XCTAssertEqual(selectionBind, "activeTab")
        XCTAssertEqual(tabs.count, 2)
        XCTAssertEqual(tabs[0].badgeBind, "unreadCount")
        XCTAssertEqual(tabs[0].shell, .screenId("homeShell"))
        XCTAssertEqual(tabs[0].cacheBlockId, "feedTab")

        if let slotNode = tabs[1].node,
           case .remoteSlot(let url, _, _, _, let shell, let cacheBlockId) = slotNode.kind {
            XCTAssertEqual(url, "https://api.example.com/slots/widget")
            XCTAssertEqual(cacheBlockId, "widgetSlot")
            if case .node(let shellNode) = shell,
               case .skeleton(let shape, _, _, _, let height, let cornerRadius) = shellNode.kind {
                XCTAssertEqual(shape, .rect)
                XCTAssertEqual(height, 80)
                XCTAssertEqual(cornerRadius, 12)
            } else {
                XCTFail("Expected inline skeleton shell node")
            }
        } else {
            XCTFail("Expected .remoteSlot decoded from screenSlot with url")
        }

        // Round-trip encode/decode preserves equality.
        let encoded = try AGUICoder.encode(decoded)
        let roundTripped = try AGUICoder.decode(encoded)
        XCTAssertEqual(roundTripped, decoded)
    }

    // MARK: - 3-Tier Zero-Wait Navigation & Fragment Decoding

    @MainActor
    func testZeroWaitThreeTierRouteResolutionAndFragmentCaching() async throws {
        let cache = AGUIBlockCache(directoryURL: nil)
        let parentDoc = AGUIDocument(
            id: "shop-app",
            title: "Shop",
            styles: [
                "brandCard": AGUIStyle(backgroundColor: "#F5C400", cornerRadius: 14)
            ],
            screens: [
                "detailShell": AGUIScreen(
                    title: "Loading Order",
                    root: AGUINode(kind: .skeleton(shape: .text, lines: 3, lineSpacing: 8, width: nil, height: nil, cornerRadius: nil))
                )
            ],
            root: AGUINode(kind: .text(text: "Home", lineLimit: nil, multilineAlignment: nil))
        )

        let store = AGUIStateStore(initialValues: ["orderId": .string("ord-77")])
        let nav = AGUINavigationController()

        // Tier 2 (Cold Cache + Shell): `cachedDocument` is nil, `shellDocument` resolves immediately at 0ms inheriting styles!
        let coldRoute = nav.navigate(
            presentation: .push,
            destination: .remotePayload(
                url: "https://api.example.com/orders/77",
                method: .get,
                title: "Order #77",
                shell: .screenId("detailShell"),
                cacheBlockId: "orderDetailScreen"
            ),
            data: AGUINavigationData(fromStateKeys: ["orderId"]),
            fromDocument: parentDoc,
            store: store,
            sourceURL: nil,
            blockCache: cache
        )
        XCTAssertNil(coldRoute.cachedDocument)
        XCTAssertNotNil(coldRoute.shellDocument)
        XCTAssertEqual(coldRoute.shellDocument?.styles["brandCard"]?.backgroundColor, "#F5C400")
        XCTAssertEqual(coldRoute.cacheBlockId, "orderDetailScreen")

        // Remote fragment fetch decodes compact AGUIScreen inheriting parent styles AND populates AGUIBlockCache!
        let mockNet = AGUIMockServiceNetworkController(
            endpoints: [
                AGUIMockServiceEndpoint(
                    method: .get,
                    host: "api.example.com",
                    pathPattern: "/orders/:id",
                    script: """
                    return {
                      status: 200,
                      headers: { ETag: '"ord-77-v1"' },
                      body: {
                        title: "Order #77 Ready",
                        state: { status: "Shipped" },
                        root: { type: "text", text: "{{status}}", style: "brandCard" }
                      }
                    };
                    """
                )
            ]
        )

        let loader = AGUIRemotePayloadLoader()
        if case .remotePayload(let req) = coldRoute.destination {
            await loader.load(
                request: req,
                using: mockNet,
                parentDocument: parentDoc,
                blockCache: cache,
                cacheBlockId: coldRoute.cacheBlockId
            )
        } else {
            XCTFail("Expected .remotePayload destination")
        }

        if case .loaded(let loadedDoc, _) = loader.state {
            XCTAssertEqual(loadedDoc.title, "Order #77 Ready")
            XCTAssertEqual(loadedDoc.state["status"], .string("Shipped"))
            XCTAssertEqual(loadedDoc.styles["brandCard"]?.backgroundColor, "#F5C400")
        } else {
            XCTFail("Expected .loaded state, got \(loader.state)")
        }

        // Tier 1 (Warm Cache Hit): Second navigation resolves `cachedDocument` immediately at 0ms!
        let warmRoute = nav.navigate(
            presentation: .push,
            destination: .remotePayload(
                url: "https://api.example.com/orders/77",
                method: .get,
                title: "Order #77",
                shell: .screenId("detailShell"),
                cacheBlockId: "orderDetailScreen"
            ),
            data: nil,
            fromDocument: parentDoc,
            store: store,
            sourceURL: nil,
            blockCache: cache
        )
        XCTAssertNotNil(warmRoute.cachedDocument)
        XCTAssertEqual(warmRoute.cachedDocument?.title, "Order #77 Ready")
        XCTAssertEqual(warmRoute.cachedDocument?.styles["brandCard"]?.backgroundColor, "#F5C400")
    }

    func testDecodeRemoteServerResponseDirectiveWithTemplateRef() throws {
        let cache = AGUIBlockCache(directoryURL: nil)
        let cachedScreen = AGUIScreen(
            title: "Driver Info",
            state: ["driver": .string("None")],
            root: AGUINode(kind: .text(text: "{{driver}}", lineLimit: nil, multilineAlignment: nil))
        )
        cache.store(
            payload: .screen(cachedScreen),
            rawData: Data("{}".utf8),
            for: AGUIBlockReference(id: "driverTpl", kind: .screen, url: "https://cdn.example.com/driver.json", version: "v1")
        )

        let directiveJSON = Data("""
        {
          "aguiResponse": "0.4",
          "templateRef": "driverTpl",
          "state": { "driver": "Samira" },
          "refresh": { "interval": 4, "endpoint": "https://api.example.com/rides/1/status" }
        }
        """.utf8)

        let parent = AGUIDocument(
            id: "taxi",
            title: "Taxi",
            styles: ["yellow": AGUIStyle(backgroundColor: "#F5C400")],
            root: AGUINode(kind: .text(text: "Root", lineLimit: nil, multilineAlignment: nil))
        )

        let doc = try AGUIRemotePayloadLoader.decodeRemoteDocument(
            from: directiveJSON,
            parentDocument: parent,
            blockCache: cache
        )
        XCTAssertEqual(doc.title, "Driver Info")
        XCTAssertEqual(doc.state["driver"], .string("Samira"))
        XCTAssertEqual(doc.refresh?.interval, 4)
        XCTAssertEqual(doc.styles["yellow"]?.backgroundColor, "#F5C400")
    }

    func testScreenSlotOverridePrefersSlotIdThenResolvedScreenId() {
        let bySlot = AGUISlotUpdate(screenId: "fromSlotId", state: ["source": .string("slotId")])
        let byResolved = AGUISlotUpdate(screenId: "fromResolved", state: ["source": .string("resolved")])
        let byStatic = AGUISlotUpdate(screenId: "fromStatic", state: ["source": .string("static")])

        let overrides: [String: AGUISlotUpdate] = [
            "drawer_stage": bySlot,
            "tracking_stage": byResolved,
            "home_stage": byStatic
        ]

        let hitSlot = AGUIScreenSlotView.resolveSlotOverride(
            slotId: "drawer_stage",
            screenId: "home_stage",
            resolvedScreenId: "tracking_stage",
            overrides: overrides
        )
        XCTAssertEqual(hitSlot, bySlot)

        let hitResolved = AGUIScreenSlotView.resolveSlotOverride(
            slotId: "unmatched_slot",
            screenId: "home_stage",
            resolvedScreenId: "tracking_stage",
            overrides: overrides
        )
        XCTAssertEqual(hitResolved, byResolved)

        let hitStatic = AGUIScreenSlotView.resolveSlotOverride(
            slotId: nil,
            screenId: "home_stage",
            resolvedScreenId: "other_stage",
            overrides: overrides
        )
        XCTAssertEqual(hitStatic, byStatic)
    }
}
