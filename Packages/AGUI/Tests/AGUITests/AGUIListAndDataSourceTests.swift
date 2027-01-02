import XCTest
@testable import AGUI

final class AGUIPhase3ListDataSourceTests: XCTestCase {
    func testListTableSwipeActionsTooltipAndContextMenuRoundTrip() throws {
        let json = """
        {
          "schemaVersion": "0.3",
          "id": "list-phase3",
          "title": "Locations",
          "state": { "query": "", "placeCache": [] },
          "root": {
            "type": "table",
            "dataSource": {
              "cacheKey": "placeCache",
              "idKey": "id",
              "queryBind": "query",
              "filterFields": ["name", "address"],
              "showAllWhenEmpty": true,
              "displayedItemsKey": "visiblePlaces",
              "remote": {
                "url": "https://mock.service.local/places",
                "method": "GET",
                "queryParam": "q",
                "debounceMs": 200,
                "minQueryLength": 1,
                "resultsPath": "places",
                "mergeStrategy": "upsert",
                "loadingKey": "isSearching",
                "errorKey": "searchError"
              }
            },
            "listStyle": "plain",
            "rowSeparator": "visible",
            "rowInsets": { "top": 8, "leading": 16, "bottom": 8, "trailing": 16 },
            "rowBackground": "#FFFFFF",
            "onItemTap": {
              "type": "javascript",
              "script": "return { appState: { selectedPlace: state.$item } };"
            },
            "leadingSwipeActions": [
              {
                "label": "Save Home",
                "systemImage": "house.fill",
                "tint": "#276EF1",
                "allowsFullSwipe": false,
                "action": {
                  "type": "javascript",
                  "script": "return { appState: { savedHome: state.$item } };"
                }
              }
            ],
            "trailingSwipeActions": [
              {
                "label": "Save Work",
                "systemImage": "briefcase.fill",
                "tint": "#111111",
                "action": {
                  "type": "javascript",
                  "script": "return { appState: { savedWork: state.$item } };"
                }
              }
            ],
            "emptyState": { "type": "text", "text": "No matching places" },
            "itemTemplate": {
              "type": "vstack",
              "longPressTooltip": {
                "title": "Save {{$item.name}}",
                "actions": [
                  {
                    "label": "Save as Home",
                    "systemImage": "house.fill",
                    "action": { "type": "javascript", "script": "return { appState: { savedHome: state.$item } };" }
                  },
                  {
                    "label": "Save as Work",
                    "systemImage": "briefcase.fill",
                    "action": { "type": "javascript", "script": "return { appState: { savedWork: state.$item } };" }
                  }
                ]
              },
              "contextMenu": [
                {
                  "label": "Copy Name",
                  "systemImage": "doc.on.doc",
                  "action": { "type": "setState", "key": "copied", "value": true }
                }
              ],
              "children": [
                { "type": "text", "text": "{{$item.name}}" },
                { "type": "text", "text": "{{$item.address}}", "visibleWhen": "$item.address" }
              ]
            }
          }
        }
        """

        let doc = try AGUICoder.decode(json)
        guard case .list(
            let itemsBind,
            let dataSource,
            _,
            let template,
            let emptyState,
            let listStyle,
            let rowSeparator,
            let rowInsets,
            let rowBackground,
            let onItemTap,
            let leadingSwipes,
            let trailingSwipes
        ) = doc.root.kind else {
            return XCTFail("Expected list node from 'table' alias")
        }

        XCTAssertNil(itemsBind)
        XCTAssertEqual(dataSource?.cacheKey, "placeCache")
        XCTAssertEqual(dataSource?.remote?.resultsPath, "places")
        XCTAssertEqual(listStyle, .plain)
        XCTAssertEqual(rowSeparator, .visible)
        XCTAssertEqual(rowInsets, AGUIPadding(top: 8, leading: 16, bottom: 8, trailing: 16))
        XCTAssertEqual(rowBackground, "#FFFFFF")
        XCTAssertEqual(onItemTap?.count, 1)
        XCTAssertEqual(leadingSwipes?.count, 1)
        XCTAssertEqual(trailingSwipes?.count, 1)
        XCTAssertNotNil(emptyState)
        XCTAssertEqual(template.longPressTooltip?.actions.count, 2)
        XCTAssertEqual(template.contextMenu?.count, 1)

        let roundTripped = try AGUICoder.decode(try AGUICoder.encode(doc))
        XCTAssertEqual(doc, roundTripped)
    }

    func testScopedItemEvaluationInterpolationStyleWhenNavigationAndJSActions() {
        let appState = AGUIAppStateStore(appId: "scope-test")
        let store = AGUIStateStore(initialValues: ["currency": .string("$")], appState: appState)
        let rowItem: AGUIValue = .object([
            "id": .string("opt-2"),
            "name": .string("Standard"),
            "price": .string("18.50"),
            "isSelected": .bool(true),
            "badgeColor": .string("#F7C600")
        ])
        let scope = AGUIEvaluationScope.item(rowItem, index: 1)

        XCTAssertEqual(store.interpolate("#{{$index}} {{$item.name}} {{currency}}{{$item.price}}", scope: scope), "#1 Standard $18.50")
        XCTAssertTrue(store.evaluateCondition("$item.isSelected", scope: scope))
        XCTAssertFalse(store.evaluateCondition("!$item.isSelected", scope: scope))

        let doc = AGUIDocument(
            id: "scope-doc",
            title: "Scope",
            styles: [
                "row": AGUIStyle(borderColor: "#DDDDDD", borderWidth: 1),
                "rowSelected": AGUIStyle(backgroundColor: "{{$item.badgeColor}}", borderColor: "#111111", borderWidth: 2)
            ],
            root: AGUINode(
                kind: .text(text: "{{$item.name}}", lineLimit: nil, multilineAlignment: nil),
                style: "row",
                styleWhen: [AGUIConditionalStyle(condition: "$item.isSelected", style: "rowSelected")]
            )
        )
        let resolved = doc.resolvedStyle(for: doc.root, store: store, scope: scope)
        XCTAssertEqual(resolved.backgroundColor, "#F7C600")
        XCTAssertEqual(resolved.borderWidth, 2)

        // Navigation data resolves $item paths from scope
        let navData = AGUINavigationData(
            fromState: ["chosen": "$item", "chosenName": "$item.name"],
            staticValues: ["title": .string("Selected {{$item.name}}")]
        )
        let resolvedNav = navData.resolve(from: store, scope: scope)
        XCTAssertEqual(resolvedNav["chosen"], rowItem)
        XCTAssertEqual(resolvedNav["chosenName"], .string("Standard"))
        XCTAssertEqual(resolvedNav["title"], .string("Selected Standard"))

        // Scoped JS action (as triggered by swipe or long-press tooltip) saves $item to $app
        let rowCtx = AGUIActionExecutionContext(document: doc, scope: scope)
        store.execute(
            .javascript(
                id: "saveHome",
                inputs: ["$item", "$index"],
                script: """
                return {
                  appState: {
                    savedHome: inputs["$item"],
                    savedFromIndex: state.$index
                  }
                };
                """,
                output: nil
            ),
            context: rowCtx
        )
        XCTAssertEqual(appState["savedHome"], rowItem)
        XCTAssertEqual(appState["savedFromIndex"], .int(1))
    }

    @MainActor
    func testDataSourceLocalCacheFilteringUpsertAndOutOfOrderNetworkResilience() async throws {
        let initialCache: [AGUIValue] = [
            .object(["id": .string("home-1"), "name": .string("Home Base"), "address": .string("10 Oak Ave")]),
            .object(["id": .string("sf-1"), "name": .string("Mission Dolores Park"), "address": .string("San Francisco, CA")])
        ]

        let dataSource = AGUIDataSource(
            cacheKey: "placeCache",
            idKey: "id",
            queryBind: "query",
            filterFields: ["name", "address"],
            showAllWhenEmpty: true,
            displayedItemsKey: "visiblePlaces",
            remote: AGUIRemoteDataSourceConfig(
                url: "https://mock.places.local/search",
                method: .get,
                queryParam: "q",
                debounceMs: 20,
                minQueryLength: 1,
                resultsPath: "places",
                mergeStrategy: .upsert,
                loadingKey: "isSearching",
                errorKey: "searchError"
            )
        )

        let store = AGUIStateStore(initialValues: [
            "query": .string(""),
            "placeCache": .array(initialCache),
            "visiblePlaces": .array([]),
            "isSearching": .bool(false),
            "searchError": .string("")
        ])

        let stub = OutOfOrderPlacesStubNetworkController()
        let ctx = AGUIActionExecutionContext(networkController: stub)
        let controller = AGUIDataSourceController(dataSource: dataSource)

        // Empty query returns full local cache
        XCTAssertEqual(controller.filteredItems(from: store).count, 2)

        // Fire slow request #1 ("San", 110ms) and fast request #2 ("San Francisco", 15ms) concurrently
        store.set("query", to: .string("San"))
        let slowTask = Task { @MainActor in
            await controller.performRemoteFetch(query: "San", sequence: 1, store: store, context: ctx)
        }

        // User keeps typing "San Francisco" before request #1 completes
        store.set("query", to: .string("San Francisco"))
        let fastTask = Task { @MainActor in
            await controller.performRemoteFetch(query: "San Francisco", sequence: 2, store: store, context: ctx)
        }

        await fastTask.value
        let afterFast = controller.filteredItems(from: store)
        let fastNames = afterFast.compactMap { $0.value(atPath: "name")?.stringValue }
        XCTAssertEqual(fastNames, ["Mission Dolores Park", "Ferry Building"])

        // Now slow request #1 returns ["San Jose Diridon", "San Francisco Airport", updated "Mission Dolores Park"]
        await slowTask.value
        let afterSlow = controller.filteredItems(from: store)
        let slowNames = afterSlow.compactMap { $0.value(atPath: "name")?.stringValue }

        // Stale "San Jose Diridon" MUST NOT appear in "San Francisco" results, while matching "San Francisco Airport" DOES appear
        XCTAssertFalse(slowNames.contains("San Jose Diridon"), "Out-of-order response must not desync live query filtering")
        XCTAssertTrue(slowNames.contains("San Francisco Airport"))
        XCTAssertTrue(slowNames.contains("Ferry Building"))
        XCTAssertTrue(slowNames.contains("Mission Dolores Park"))

        // Verify upsert deduplicated sf-1 in place (no duplicate IDs in cache)
        let fullCache = store["placeCache"]?.arrayValue ?? []
        let sf1Entries = fullCache.filter { $0.value(atPath: "id")?.stringValue == "sf-1" }
        XCTAssertEqual(sf1Entries.count, 1)
        XCTAssertEqual(sf1Entries.first?.value(atPath: "address")?.stringValue, "San Francisco, CA (Updated)")

        // Backspacing to "San" now finds "San Jose Diridon" instantaneously from the local cache
        store.set("query", to: .string("San"))
        let backspacedNames = controller.filteredItems(from: store).compactMap { $0.value(atPath: "name")?.stringValue }
        XCTAssertTrue(backspacedNames.contains("San Jose Diridon"))
        XCTAssertTrue(backspacedNames.contains("San Francisco Airport"))

        controller.cancel()
    }

    func testListRefreshLayoutTopMarginClearance() {
        XCTAssertEqual(AGUIListRefreshLayout.topContentMargin(hasRefresh: false, isRefreshing: false), 0)
        XCTAssertEqual(AGUIListRefreshLayout.topContentMargin(hasRefresh: false, isRefreshing: true), 0)
        XCTAssertEqual(
            AGUIListRefreshLayout.topContentMargin(hasRefresh: true, isRefreshing: false),
            AGUIListRefreshLayout.restingTopMargin
        )
        XCTAssertEqual(
            AGUIListRefreshLayout.topContentMargin(hasRefresh: true, isRefreshing: true),
            AGUIListRefreshLayout.refreshingTopMargin
        )
        XCTAssertGreaterThan(
            AGUIListRefreshLayout.refreshingTopMargin,
            AGUIListRefreshLayout.restingTopMargin
        )
    }
}

private final class OutOfOrderPlacesStubNetworkController: AGUINetworkControlling, Sendable {
    func send(_ request: AGUINetworkRequest) async throws -> AGUINetworkResponse {
        let query = request.parameters["q"]?.stringValue ?? ""
        if query == "San" {
            try await Task.sleep(nanoseconds: 110_000_000)
            let payload = """
            {
              "places": [
                { "id": "sj-1", "name": "San Jose Diridon", "address": "San Jose, CA" },
                { "id": "sfo-1", "name": "San Francisco Airport", "address": "San Francisco, CA" },
                { "id": "sf-1", "name": "Mission Dolores Park", "address": "San Francisco, CA (Updated)" }
              ]
            }
            """
            return AGUINetworkResponse(data: Data(payload.utf8), statusCode: 200)
        } else {
            try await Task.sleep(nanoseconds: 15_000_000)
            let payload = """
            {
              "places": [
                { "id": "sf-2", "name": "Ferry Building", "address": "San Francisco, CA" }
              ]
            }
            """
            return AGUINetworkResponse(data: Data(payload.utf8), statusCode: 200)
        }
    }
}
