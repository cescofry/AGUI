import XCTest
import AGUI
@testable import AGUI_Samples

/// Host app tests for `AGUI-Samples`: `PayloadLibraryStore`, bundled `showcase.json`,
/// and bundled portable skill example payloads.
/// Core `AGUI` library unit tests live in `Packages/AGUI/Tests/AGUITests/`.
// TODO: Split AGUI_SamplesTests.swift into per-feature test files if it grows past ~1,200 lines (see ARCHITECTURE.md §4).
final class AGUI_SamplesTests: XCTestCase {

    // MARK: - Bundled Showcase Payload Tests

    func testBundledShowcaseLoadsAndContainsAllCapabilitiesWithoutUnknowns() throws {
        let tempStorage = FileManager.default.temporaryDirectory
            .appendingPathComponent("agui-tests-\(UUID().uuidString)")
            .appendingPathComponent("payloads.json")

        let library = PayloadLibraryStore(storageURL: tempStorage, bundle: .main)
        let showcase = try XCTUnwrap(library.payloads.first)

        XCTAssertTrue(showcase.isBundled)
        XCTAssertEqual(showcase.document.id, "agui-v0.2-showcase")
        XCTAssertEqual(showcase.document.schemaVersion, "0.2")

        let badge = try XCTUnwrap(showcase.document.artifacts["embeddedBadge"])
        if case .base64(let rawData) = badge.source {
            let decoded = try XCTUnwrap(AGUIArtifactDecoder.decodeBase64Data(rawData))
            XCTAssertTrue(decoded.starts(with: [0x89, 0x50, 0x4E, 0x47]))
        } else {
            XCTFail("Expected base64 image artifact for embeddedBadge")
        }

        var allNodes: [AGUINode] = []
        var allActions: [AGUIAction] = []
        var allBindings: [AGUIBinding] = showcase.document.bindings

        func collectActions(_ actions: [AGUIAction]) {
            for action in actions {
                allActions.append(action)
                switch action {
                case .sequence(let nested), .startTimer(_, _, _, let nested):
                    collectActions(nested)
                default:
                    break
                }
            }
        }

        func collect(_ node: AGUINode) {
            allNodes.append(node)
            switch node.kind {
            case .vstack(_, _, let children),
                 .hstack(_, _, let children),
                 .zstack(_, let children),
                 .scroll(_, _, let children):
                children.forEach(collect)
            case .button(_, _, let actions, _):
                collectActions(actions)
            default:
                break
            }
        }

        collect(showcase.document.root)
        if let lifecycle = showcase.document.lifecycle {
            collectActions(lifecycle.willActivate)
            collectActions(lifecycle.willDeactivate)
        }
        for (_, screen) in showcase.document.screens {
            allBindings.append(contentsOf: screen.bindings)
            collect(screen.root)
            if let lifecycle = screen.lifecycle {
                collectActions(lifecycle.willActivate)
                collectActions(lifecycle.willDeactivate)
            }
        }

        let allKinds = allNodes.map(\.kind)
        XCTAssertFalse(allKinds.contains { if case .unknown = $0 { return true }; return false })
        XCTAssertFalse(allActions.contains { if case .unknown = $0 { return true }; return false })
        XCTAssertFalse(allBindings.contains { if case .unknown = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .toggle = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .textField = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .textArea = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .picker(_, _, let optionsBind, _, _, _) = $0 { return optionsBind != nil }; return false })
        XCTAssertTrue(allKinds.contains { if case .image(_, _, let url, _, _) = $0 { return url != nil }; return false })
        XCTAssertTrue(allKinds.contains { if case .datePicker = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .slider = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .link = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .map = $0 { return true }; return false })
        XCTAssertTrue(allKinds.contains { if case .webView = $0 { return true }; return false })
        XCTAssertTrue(allNodes.contains { $0.disabledWhen != nil })

        XCTAssertNotNil(showcase.document.screens["details"])
        XCTAssertNotNil(showcase.document.screens["quickModal"])
        XCTAssertNotNil(showcase.document.screens["jsForm"])
        XCTAssertNotNil(showcase.document.screens["jsFormSuccess"])
        XCTAssertTrue(allBindings.contains { if case .javascript = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .javascript = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .navigate(.push, .screen, _) = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .navigate(.modal, .screen, _) = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .navigate(.push, .remotePayload, _) = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .navigate(.push, .webView, _) = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .startTimer = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .cancelTimer = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .pop = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .popToRoot = $0 { return true }; return false })
        XCTAssertTrue(allActions.contains { if case .dismiss = $0 { return true }; return false })

        // Execute embedded jsForm reactive binder live via JavaScriptCore
        let jsFormDoc = try XCTUnwrap(showcase.document.makeScreenDocument(screenId: "jsForm"))
        let formStore = AGUIStateStore(initialValues: jsFormDoc.state, bindings: jsFormDoc.bindings)
        formStore.activate(lifecycle: jsFormDoc.lifecycle)
        XCTAssertEqual(formStore["canSubmit"], .bool(false))
        formStore.set("formUsername", to: .string("alex"))
        formStore.set("formEmail", to: .string("alex@example.com"))
        formStore.set("formCountry", to: .string("Italy"))
        XCTAssertEqual(formStore["canSubmit"], .bool(true))
        XCTAssertEqual(formStore.value(forPath: "submissionPayload.email"), .string("alex@example.com"))

        // Verify v0.3 Feature Lab bundled payload decodes cleanly with zero unknowns
        let lab = try XCTUnwrap(library.payloads.first(where: { $0.id == "agui-v0.3-feature-lab" }))
        XCTAssertTrue(lab.isBundled)
        XCTAssertEqual(lab.document.schemaVersion, "0.3")
        XCTAssertEqual(lab.document.permissions.count, 1)
        XCTAssertEqual(lab.document.mockServices.count, 3)
        XCTAssertEqual(lab.document.persistedAppStateKeys, ["primaryPin", "secondaryPin"])
        assertZeroUnknowns(in: lab.document, fileName: "v03-feature-lab.json")

        // Verify v0.4 Feature Lab bundled payload decodes cleanly with zero unknowns
        let v04Lab = try XCTUnwrap(library.payloads.first(where: { $0.id == "agui-v0.4-feature-lab" }))
        XCTAssertTrue(v04Lab.isBundled)
        XCTAssertEqual(v04Lab.document.schemaVersion, "0.4")
        XCTAssertEqual(v04Lab.document.imports.count, 1)
        XCTAssertEqual(v04Lab.document.prefetch.count, 1)
        XCTAssertEqual(v04Lab.document.blocks.count, 1)
        XCTAssertEqual(v04Lab.document.actions.count, 1)
        XCTAssertEqual(v04Lab.document.mockServices.count, 8)
        assertZeroUnknowns(in: v04Lab.document, fileName: "v04-feature-lab.json")
    }

    // MARK: - PayloadLibraryStore Tests

    func testPayloadLibraryStoreImportsPersistsAndDeletesPayloads() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("agui-store-\(UUID().uuidString)", isDirectory: true)
        let storageURL = tempDir.appendingPathComponent("saved.json")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = PayloadLibraryStore(storageURL: storageURL, bundle: .main)
        let initialCount = library.payloads.count

        let sampleJSON = """
        {
          "schemaVersion": "0.2",
          "id": "custom-imported-app",
          "title": "Imported App",
          "root": { "type": "text", "text": "Hello" }
        }
        """
        let imported = try library.importJSONData(Data(sampleJSON.utf8), source: .file("sample.json"))
        XCTAssertEqual(imported.document.title, "Imported App")
        XCTAssertEqual(library.payloads.count, initialCount + 1)

        let reloadedLibrary = PayloadLibraryStore(storageURL: storageURL, bundle: .main)
        XCTAssertTrue(reloadedLibrary.payloads.contains(where: { $0.id == "custom-imported-app" }))

        if let bundled = reloadedLibrary.payloads.first(where: { $0.isBundled }) {
            reloadedLibrary.delete(bundled)
            XCTAssertTrue(reloadedLibrary.payloads.contains(where: { $0.id == bundled.id }))
        }
        reloadedLibrary.delete(imported)
        XCTAssertFalse(reloadedLibrary.payloads.contains(where: { $0.id == "custom-imported-app" }))
    }

    func testPayloadLibraryStoreBulkDeleteByIDsProtectsBundledPayloads() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("agui-bulk-delete-\(UUID().uuidString)", isDirectory: true)
        let storageURL = tempDir.appendingPathComponent("saved.json")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let library = PayloadLibraryStore(storageURL: storageURL, bundle: .main)
        XCTAssertFalse(library.hasUserPayloads)
        let bundledIDs = Set(library.payloads.filter(\.isBundled).map(\.id))

        func importApp(id: String, title: String) throws -> SavedPayload {
            let json = """
            {
              "schemaVersion": "0.3",
              "id": "\(id)",
              "title": "\(title)",
              "root": { "type": "text", "text": "\(title)" }
            }
            """
            return try library.importJSONData(Data(json.utf8), source: .url("https://example.com/\(id).json"))
        }

        let app1 = try importApp(id: "user-app-1", title: "App One")
        let app2 = try importApp(id: "user-app-2", title: "App Two")
        let app3 = try importApp(id: "user-app-3", title: "App Three")
        XCTAssertTrue(library.hasUserPayloads)

        var idsToDelete: Set<String> = [app1.id, app2.id]
        if let firstBundled = bundledIDs.first {
            idsToDelete.insert(firstBundled)
        }
        library.delete(ids: idsToDelete)

        XCTAssertFalse(library.payloads.contains(where: { $0.id == app1.id }))
        XCTAssertFalse(library.payloads.contains(where: { $0.id == app2.id }))
        XCTAssertTrue(library.payloads.contains(where: { $0.id == app3.id }))
        for bid in bundledIDs {
            XCTAssertTrue(library.payloads.contains(where: { $0.id == bid }))
        }
        XCTAssertTrue(library.hasUserPayloads)

        // Verify persistence across reload and deleting the final user payload
        let reloaded = PayloadLibraryStore(storageURL: storageURL, bundle: .main)
        XCTAssertFalse(reloaded.payloads.contains(where: { $0.id == app1.id }))
        XCTAssertTrue(reloaded.payloads.contains(where: { $0.id == app3.id }))
        reloaded.delete(ids: [app3.id])
        XCTAssertFalse(reloaded.hasUserPayloads)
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

    func testPayloadLibraryStoreImportsFromURLUsingNetworkController() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("agui-net-import-\(UUID().uuidString)", isDirectory: true)
        let storageURL = tempDir.appendingPathComponent("saved.json")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let mock = SamplesMockNetworkController()
        let json = """
        {
          "schemaVersion": "0.2",
          "id": "url-loaded-app",
          "title": "URL Loaded App",
          "root": { "type": "text", "text": "Fetched via AGUINetworkController" }
        }
        """
        mock.setResult(.success(AGUINetworkResponse(data: Data(json.utf8), statusCode: 200)))

        let library = PayloadLibraryStore(storageURL: storageURL, bundle: .main, networkController: mock)
        let saved = try await library.importFromURL("https://example.com/app.json")
        XCTAssertEqual(saved.document.id, "url-loaded-app")
        XCTAssertEqual(saved.source, .url("https://example.com/app.json"))
    }

    @MainActor
    func testPayloadLibraryStoreLiveURLRefreshWithETag304And200Update() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("agui-live-refresh-\(UUID().uuidString)", isDirectory: true)
        let storageURL = tempDir.appendingPathComponent("saved.json")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let cache = AGUIBlockCache(directoryURL: nil)
        cache.store(
            payload: .styles(["hero": AGUIStyle(fontSize: 24)]),
            rawData: Data("{}".utf8),
            for: AGUIBlockReference(id: "shared-theme", kind: .styles, url: "https://cdn.example.com/theme.json", version: "v1")
        )

        let mock = SamplesMockNetworkController()
        let v1JSON = """
        {
          "schemaVersion": "0.4",
          "id": "live-taxi-app",
          "title": "Taxi v1",
          "root": { "type": "text", "text": "v1" }
        }
        """
        mock.setResult(.success(AGUINetworkResponse(data: Data(v1JSON.utf8), statusCode: 200, headers: ["ETag": "\"etag-v1\""])))

        let library = PayloadLibraryStore(
            storageURL: storageURL,
            bundle: .main,
            networkController: mock,
            blockCache: cache
        )
        let saved = try await library.importFromURL("https://taxi.us-central1.run.app/agui/app.json")
        XCTAssertTrue(saved.isLiveURL)
        XCTAssertEqual(saved.hostLabel, "taxi.us-central1.run.app")
        XCTAssertEqual(saved.etag, "\"etag-v1\"")
        XCTAssertEqual(mock.lastRequest?.headers[AGUIBlockCache.cachedBlocksHeaderName], "shared-theme@v1")

        // HTTP 304 Not Modified keeps cached document and sends If-None-Match.
        mock.setResult(.success(AGUINetworkResponse(data: Data(), statusCode: 304, headers: ["ETag": "\"etag-v1\""])))
        let notMod = try await library.refresh(saved)
        XCTAssertEqual(mock.lastRequest?.headers["If-None-Match"], "\"etag-v1\"")
        if case .notModified(let kept) = notMod {
            XCTAssertEqual(kept.document.title, "Taxi v1")
        } else {
            XCTFail("Expected .notModified outcome")
        }

        // HTTP 200 updates document, ETag, and persists across reload.
        let v2JSON = """
        {
          "schemaVersion": "0.4",
          "id": "live-taxi-app",
          "title": "Taxi v2",
          "root": { "type": "text", "text": "v2" }
        }
        """
        mock.setResult(.success(AGUINetworkResponse(data: Data(v2JSON.utf8), statusCode: 200, headers: ["ETag": "\"etag-v2\""])))
        let updatedOutcome = try await library.refresh(saved)
        if case .updated(let updated) = updatedOutcome {
            XCTAssertEqual(updated.document.title, "Taxi v2")
            XCTAssertEqual(updated.etag, "\"etag-v2\"")
        } else {
            XCTFail("Expected .updated outcome")
        }

        let reloaded = PayloadLibraryStore(storageURL: storageURL, bundle: .main)
        let persisted = try XCTUnwrap(reloaded.userPayloads.first(where: { $0.id == "live-taxi-app" }))
        XCTAssertEqual(persisted.document.title, "Taxi v2")
        XCTAssertEqual(persisted.etag, "\"etag-v2\"")
    }

    func testAGUIDeepLinkParsingForOpenInstallAndQRScannedURLs() throws {
        let openURL = try XCTUnwrap(URL(string: "agui://open?url=https%3A%2F%2Ftaxi.run.app%2Fapp.json"))
        let parsedOpen = try XCTUnwrap(AGUIDeepLinkRequest.parse(openURL))
        XCTAssertEqual(parsedOpen.mode, .open)
        XCTAssertEqual(parsedOpen.urlString, "https://taxi.run.app/app.json")
        XCTAssertEqual(parsedOpen.host, "taxi.run.app")

        let installURL = try XCTUnwrap(URL(string: "agui://install?url=https%3A%2F%2Fn8n.example.com%2Fwebhook%2Fagui"))
        let parsedInstall = try XCTUnwrap(AGUIDeepLinkRequest.parse(installURL))
        XCTAssertEqual(parsedInstall.mode, .install)
        XCTAssertEqual(parsedInstall.host, "n8n.example.com")

        let qrHTTPS = try XCTUnwrap(AGUIDeepLinkRequest.parseScannedString("https://demo.example.com/app.json"))
        XCTAssertEqual(qrHTTPS.mode, .open)
        XCTAssertEqual(qrHTTPS.host, "demo.example.com")

        // Reject unsupported or unsafe schemes.
        XCTAssertNil(AGUIDeepLinkRequest.parseScannedString("agui://open?url=ftp%3A%2F%2Fbad.example.com%2Fa.json"))
        XCTAssertNil(AGUIDeepLinkRequest.parseScannedString("agui://open"))
        XCTAssertNil(AGUIDeepLinkRequest.parseScannedString("not a url"))
    }

    // MARK: - Bundled Skill Examples & Clean-Room Car-Finder End-to-End Tests

    @MainActor
    func testSkillExamplePayloadsDecodeCleanlyAndPassBlindCarFinderStressTest() throws {
        let testBundle = Bundle(for: AGUI_SamplesTests.self)
        let expectedNames = [
            "validated-form",
            "blind-car-finder-app",
            "blind-car-finder-report-received"
        ]

        var docs: [String: AGUIDocument] = [:]
        for name in expectedNames {
            let fileURL = try XCTUnwrap(
                testBundle.url(forResource: name, withExtension: "json"),
                "Missing test resource \(name).json in AGUI-SamplesTests bundle"
            )
            let doc = try AGUICoder.decode(try Data(contentsOf: fileURL))
            XCTAssertEqual(doc.schemaVersion, "0.2")
            assertZeroUnknowns(in: doc, fileName: "\(name).json")
            docs["\(name).json"] = doc
        }

        // Execute clean-room blind-generated Car Finder payloads end-to-end in JavaScriptCore
        let blindApp = try XCTUnwrap(docs["blind-car-finder-app.json"])
        let blindScreenD = try XCTUnwrap(docs["blind-car-finder-report-received.json"])

        // Screen A
        let blindA = AGUIStateStore(initialValues: blindApp.state, bindings: blindApp.bindings)
        blindA.activate(lifecycle: blindApp.lifecycle)
        XCTAssertEqual(blindA["canSubmit"], .bool(false))
        blindA.set("selectedBrand", to: .string("BMW"))
        XCTAssertEqual(blindA["availableCars"]?.arrayValue?.count, 10)
        XCTAssertEqual(blindA["canSubmit"], .bool(false))
        blindA.set("selectedCar", to: .string("X5"))
        XCTAssertEqual(blindA["canSubmit"], .bool(true))
        XCTAssertFalse(blindA["selectedCarDetails"]?.objectValue?.isEmpty ?? true)

        // Screen B
        let blindBDoc = try XCTUnwrap(blindApp.makeScreenDocument(screenId: "carDetails"))
        let blindB = AGUIStateStore(initialValues: blindBDoc.state, bindings: blindBDoc.bindings)
        let blindNav = AGUINavigationController()
        blindNav.push(AGUINavigationRoute(destination: .document(blindBDoc)))
        let blindCtxB = AGUIActionExecutionContext(document: blindBDoc, navigation: blindNav)
        blindB.activate(
            input: [
                "brand": .string("BMW"),
                "car": .string("X5"),
                "details": blindA["selectedCarDetails"] ?? .object([:])
            ],
            lifecycle: blindBDoc.lifecycle,
            context: blindCtxB
        )
        XCTAssertEqual(blindB["timerText"], .string("01:00"))
        XCTAssertEqual(blindB["offersExpired"], .bool(false))
        XCTAssertTrue(blindB["carImageURL"]?.stringValue?.contains("cdn.imagin.studio") ?? false)
        XCTAssertTrue(blindB["carvanaURL"]?.stringValue?.contains("bmw-x5") ?? false)
        XCTAssertTrue(blindB["autotraderURL"]?.stringValue?.contains("bmw/x5") ?? false)
        XCTAssertTrue(blindB.activeTimerIDs.contains("offerCountdown"))

        // Verify countdown expiration disables controls & arms 5s redirect
        blindB.set("secondsRemaining", to: .int(0))
        XCTAssertEqual(blindB["offersExpired"], .bool(true))
        XCTAssertFalse(blindB.activeTimerIDs.contains("offerCountdown"))
        XCTAssertTrue(blindB.activeTimerIDs.contains("expiredRedirect"))
        blindB.deactivate(lifecycle: blindBDoc.lifecycle, context: blindCtxB)
        XCTAssertTrue(blindB.activeTimerIDs.isEmpty)

        // Screen C
        let blindCDoc = try XCTUnwrap(blindApp.makeScreenDocument(screenId: "reportMissing"))
        let blindC = AGUIStateStore(initialValues: blindCDoc.state, bindings: blindCDoc.bindings)
        blindC.activate(lifecycle: blindCDoc.lifecycle)
        XCTAssertEqual(blindC["canSubmitReport"], .bool(false))
        blindC.set("selectedBrand", to: .string("Audi"))
        blindC.set("missingCarName", to: .string("RS6 Avant"))
        XCTAssertEqual(blindC["canSubmitReport"], .bool(true))

        blindC.set("reportType", to: .string("brand"))
        XCTAssertEqual(blindC["canSubmitReport"], .bool(false))
        blindC.set("missingBrandName", to: .string("Rivian"))
        XCTAssertEqual(blindC["canSubmitReport"], .bool(true))

        // Screen D (remote confirmation)
        let blindD = AGUIStateStore(initialValues: blindScreenD.state, bindings: blindScreenD.bindings)
        blindD.activate(
            input: ["reportType": .string("car"), "reportTypeLabel": .string("Missing Car"), "brand": .string("Audi"), "car": .string("RS6 Avant")],
            lifecycle: blindScreenD.lifecycle
        )
        XCTAssertEqual(blindD["hasCarName"], .bool(true))
        XCTAssertTrue(blindD["thankYouTitle"]?.stringValue?.contains("Audi RS6 Avant") ?? false)
        XCTAssertTrue(blindD["thankYouDetail"]?.stringValue?.contains("RS6 Avant") ?? false)
        XCTAssertTrue(blindD["thankYouDetail"]?.stringValue?.contains("Audi") ?? false)
    }

    // MARK: - Clean-Room Blind Taxi App End-to-End Test (v0.3)

    @MainActor
    func testCleanRoomBlindTaxiAppDecodesAndRunsEndToEndFlow() async throws {
        let testBundle = Bundle(for: AGUI_SamplesTests.self)
        let fileURL = try XCTUnwrap(
            testBundle.url(forResource: "blind-taxi-app", withExtension: "json"),
            "Missing blind-taxi-app.json in AGUI-SamplesTests bundle"
        )
        let doc = try AGUICoder.decode(try Data(contentsOf: fileURL))

        // 1. Structural & v0.3 contract checks
        XCTAssertEqual(doc.schemaVersion, "0.3")
        XCTAssertEqual(doc.id, "taxi-ride-app")
        XCTAssertEqual(doc.title, "Taxi")
        XCTAssertEqual(doc.permissions.map(\.type), [.locationWhenInUse])
        XCTAssertEqual(Set(doc.persistedAppStateKeys), Set(["savedHome", "savedWork"]))
        XCTAssertEqual(doc.mockServices.count, 5)
        for screenID in ["locationEditor", "rideFlow", "productSelection", "confirmation", "onTrip", "tripComplete"] {
            XCTAssertNotNil(doc.screens[screenID], "Missing embedded screen '\(screenID)'")
        }
        assertZeroUnknowns(in: doc, fileName: "blind-taxi-app.json")

        // Verify shared matchedGeometryId hero exists on both Home root and Location Editor
        XCTAssertTrue(doc.root.collectMatchedGeometryIDs().contains("whereToHero"))
        let editorDoc = try XCTUnwrap(doc.makeScreenDocument(screenId: "locationEditor"))
        XCTAssertTrue(editorDoc.root.collectMatchedGeometryIDs().contains("whereToHero"))

        // 2. Verify Home screen reactive shortcuts with isolated UserDefaults
        let suiteName = "com.cescofry.AGUI.tests.taxi.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let appState = AGUIAppStateStore(document: doc, userDefaults: defaults)
        let homeStore = AGUIStateStore(initialValues: doc.state, bindings: doc.bindings, appState: appState)
        homeStore.activate(lifecycle: nil)
        XCTAssertEqual(homeStore["hasSavedHome"], .bool(false))
        XCTAssertEqual(homeStore["homeShortcutTitle"], .string("Set Home"))

        // Simulate saving Home & Work from Location Editor (via swipe or long-press tooltip)
        let savedHome: AGUIValue = .object([
            "id": .string("place-ferry"),
            "name": .string("Ferry Building Marketplace"),
            "address": .string("1 Ferry Building, Embarcadero, San Francisco"),
            "latitude": .double(37.7955),
            "longitude": .double(-122.3937)
        ])
        let savedWork: AGUIValue = .object([
            "id": .string("place-salesforce"),
            "name": .string("Salesforce Transit Center & Park"),
            "address": .string("425 Mission St, Financial District, San Francisco"),
            "latitude": .double(37.7897),
            "longitude": .double(-122.3969)
        ])
        appState.set("savedHome", to: savedHome)
        appState.set("savedWork", to: savedWork)

        XCTAssertEqual(homeStore["hasSavedHome"], .bool(true))
        XCTAssertEqual(homeStore["homeShortcutTitle"], .string("Ferry Building Marketplace"))
        XCTAssertEqual(homeStore["hasSavedWork"], .bool(true))
        XCTAssertEqual(homeStore["workShortcutTitle"], .string("Salesforce Transit Center & Park"))

        // Confirm persistence across a fresh AGUIAppStateStore instance
        let reloadedAppState = AGUIAppStateStore(document: doc, userDefaults: defaults)
        XCTAssertEqual(reloadedAppState.value(forPath: "savedHome.name"), .string("Ferry Building Marketplace"))
        XCTAssertEqual(reloadedAppState.value(forPath: "savedWork.name"), .string("Salesforce Transit Center & Park"))

        // 3. Exercise all 5 in-process mockServices endpoints end-to-end
        let mockController = AGUIMockServiceNetworkController(
            endpoints: doc.mockServices,
            initialState: doc.mockServerState
        )

        // 3a. GET /places/search?q=airport
        let searchResp = try await mockController.send(AGUINetworkRequest(
            url: "https://api.taxi.local/places/search",
            method: .get,
            parameters: ["q": .string("airport")]
        ))
        XCTAssertEqual(searchResp.statusCode, 200)
        let searchValue = try JSONDecoder().decode(AGUIValue.self, from: searchResp.data)
        let foundItems = try XCTUnwrap(searchValue.objectValue?["items"]?.arrayValue)
        XCTAssertTrue(foundItems.contains { $0.objectValue?["id"] == .string("place-sfo") })

        // 3b. POST /quotes
        let pickupObj = appState["pickupPlace"] ?? .object([
            "name": .string("Downtown SF"),
            "latitude": .double(37.7897),
            "longitude": .double(-122.4014)
        ])
        let dropoffObj = try XCTUnwrap(foundItems.first)
        let quotesResp = try await mockController.send(AGUINetworkRequest(
            url: "https://api.taxi.local/quotes",
            method: .post,
            parameters: ["pickup": pickupObj, "dropoff": dropoffObj],
            encoding: .jsonBody
        ))
        XCTAssertEqual(quotesResp.statusCode, 200)
        let quotesValue = try JSONDecoder().decode(AGUIValue.self, from: quotesResp.data)
        let quotesList = try XCTUnwrap(quotesValue.objectValue?["quotes"]?.arrayValue)
        XCTAssertEqual(quotesList.count, 4)

        // Verify productSelection reactive projection expands the tapped product
        let productDoc = try XCTUnwrap(doc.makeScreenDocument(screenId: "productSelection"))
        let productStore = AGUIStateStore(initialValues: productDoc.state, bindings: productDoc.bindings, appState: appState)
        productStore.activate(lifecycle: nil)
        productStore.set("rawQuotes", to: .array(quotesList))
        productStore.set("selectedProductId", to: .string("taxi-xl"))
        let displayQuotes = try XCTUnwrap(productStore["displayQuotes"]?.arrayValue)
        let selectedRow = try XCTUnwrap(displayQuotes.first { $0.objectValue?["id"] == .string("taxi-xl") })
        XCTAssertEqual(selectedRow.objectValue?["isSelected"], .bool(true))
        XCTAssertEqual(productStore["selectedProductName"], .string("Taxi XL"))

        // 3c. POST /rides (dispatch)
        let chosenProduct = try XCTUnwrap(quotesList.first { $0.objectValue?["id"] == .string("taxi-xl") })
        let dispatchResp = try await mockController.send(AGUINetworkRequest(
            url: "https://api.taxi.local/rides",
            method: .post,
            parameters: ["pickup": pickupObj, "dropoff": dropoffObj, "product": chosenProduct],
            encoding: .jsonBody
        ))
        XCTAssertEqual(dispatchResp.statusCode, 201)
        let createdTrip = try JSONDecoder().decode(AGUIValue.self, from: dispatchResp.data)
        let tripId = try XCTUnwrap(createdTrip.objectValue?["tripId"]?.stringValue)
        XCTAssertEqual(createdTrip.objectValue?["status"], .string("searching"))

        // 3d. Poll GET /rides/:tripId/status across all 8 steps (searching -> en_route -> on_trip -> completed)
        var observedPhases: [String] = []
        var sawDriverHeading = false
        for _ in 1...8 {
            let pollResp = try await mockController.send(AGUINetworkRequest(
                url: "https://api.taxi.local/rides/\(tripId)/status",
                method: .get
            ))
            XCTAssertEqual(pollResp.statusCode, 200)
            let pollVal = try JSONDecoder().decode(AGUIValue.self, from: pollResp.data)
            let status = try XCTUnwrap(pollVal.objectValue?["status"]?.stringValue)
            observedPhases.append(status)
            if let heading = pollVal.objectValue?["driverLocation"]?.objectValue?["heading"]?.doubleValue {
                XCTAssertGreaterThanOrEqual(heading, 0)
                XCTAssertLessThan(heading, 360)
                sawDriverHeading = true
            }
        }
        XCTAssertEqual(observedPhases, [
            "searching",
            "en_route", "en_route", "en_route",
            "on_trip", "on_trip", "on_trip",
            "completed"
        ])
        XCTAssertTrue(sawDriverHeading)

        // 3e. Verify tripComplete rating & tip reactive calculation + POST /rides/:tripId/feedback
        let completeDoc = try XCTUnwrap(doc.makeScreenDocument(screenId: "tripComplete"))
        appState.set("activeTrip", to: createdTrip)
        let completeStore = AGUIStateStore(initialValues: completeDoc.state, bindings: completeDoc.bindings, appState: appState)
        completeStore.activate(lifecycle: nil)
        completeStore.set("rating", to: .int(3))
        completeStore.set("tipAmount", to: .int(5))
        XCTAssertEqual(completeStore["star3Filled"], .bool(true))
        XCTAssertEqual(completeStore["star4Filled"], .bool(false))
        XCTAssertEqual(completeStore["star5Filled"], .bool(false))
        XCTAssertEqual(completeStore["star3Icon"], .string("star.fill"))
        XCTAssertEqual(completeStore["star4Icon"], .string("star"))
        XCTAssertEqual(completeStore["tip5Selected"], .bool(true))

        // Verify star slot conditional styles resolve to dark/yellow for <=3 and light/gray for >3
        if case .zstack(_, let rootChildren) = completeDoc.root.kind,
           let modalCard = rootChildren.first,
           case .vstack(_, _, let modalChildren) = modalCard.kind,
           modalChildren.count > 2,
           case .vstack(_, _, let ratingChildren) = modalChildren[2].kind,
           ratingChildren.count > 1,
           case .hstack(_, _, let starSlots) = ratingChildren[1].kind,
           starSlots.count == 5 {
            let star3Style = completeDoc.resolvedStyle(for: starSlots[2], store: completeStore)
            let star4Style = completeDoc.resolvedStyle(for: starSlots[3], store: completeStore)
            XCTAssertEqual(star3Style.backgroundColor, "#111827")
            XCTAssertEqual(star3Style.foregroundColor, "#FFD400")
            XCTAssertEqual(star4Style.backgroundColor, "#FFFFFF")
            XCTAssertEqual(star4Style.foregroundColor, "#9CA3AF")
        } else {
            XCTFail("Expected 5 star slot nodes in tripComplete modal")
        }

        let feedbackResp = try await mockController.send(AGUINetworkRequest(
            url: "https://api.taxi.local/rides/\(tripId)/feedback",
            method: .post,
            parameters: ["rating": .int(4), "tipAmount": .int(5)],
            encoding: .jsonBody
        ))
        XCTAssertEqual(feedbackResp.statusCode, 200)
        let feedbackVal = try JSONDecoder().decode(AGUIValue.self, from: feedbackResp.data)
        XCTAssertEqual(feedbackVal.objectValue?["ok"], .bool(true))
        XCTAssertNotNil(feedbackVal.objectValue?["totalPaidText"]?.stringValue)
    }

    // MARK: - Clean-Room CityCab v0.4 + Cloud Run Fixtures Test

    @MainActor
    func testCleanRoomTaxiV04DecodesResolvesExternalBlocksAndZeroUnknowns() async throws {
        let testBundle = Bundle(for: AGUI_SamplesTests.self)
        func loadFixture(_ name: String) throws -> Data {
            let url = try XCTUnwrap(
                testBundle.url(forResource: name, withExtension: "json"),
                "Missing \(name).json in AGUI-SamplesTests bundle"
            )
            return try Data(contentsOf: url)
        }

        let appData = try loadFixture("taxi-v04-app")
        let themeData = try loadFixture("taxi-theme")
        let macrosData = try loadFixture("taxi-macros")
        let badgeData = try loadFixture("driver-badge")
        let receiptData = try loadFixture("trip-receipt")

        let doc = try AGUICoder.decode(appData)
        XCTAssertEqual(doc.schemaVersion, "0.4")
        XCTAssertTrue(doc.mockServices.isEmpty, "v0.4 Cloud Run Taxi app must have zero client mockServices")
        XCTAssertEqual(doc.permissions.map(\.type), [.locationWhenInUse])
        XCTAssertEqual(doc.imports.count, 3)
        XCTAssertEqual(doc.prefetch.count, 1)
        assertZeroUnknowns(in: doc, fileName: "taxi-v04-app.json")

        // Verify standalone block decoding
        let themeBlock = try AGUIBlockPayload.decode(from: themeData, expectedKind: .styles, blockId: "taxi-theme")
        if case .styles(let styleMap) = themeBlock {
            XCTAssertFalse(styleMap.isEmpty)
        } else {
            XCTFail("Expected styles block payload")
        }
        let macrosBlock = try AGUIBlockPayload.decode(from: macrosData, expectedKind: .actions, blockId: "taxi-macros")
        if case .actions(let actionMap) = macrosBlock {
            XCTAssertFalse(actionMap.isEmpty)
        } else {
            XCTFail("Expected actions block payload")
        }
        _ = try AGUIBlockPayload.decode(from: badgeData, expectedKind: .node, blockId: "driver-badge")
        _ = try AGUIBlockPayload.decode(from: receiptData, expectedKind: .screen, blockId: "trip-receipt")

        // Verify AGUIBlockResolver populates AGUIBlockCache for imports + prefetch and serves 0-network cache hits
        let fixtureMap: [String: Data] = [
            "taxi-theme.json": themeData,
            "taxi-macros.json": macrosData,
            "driver-badge.json": badgeData,
            "trip-receipt.json": receiptData
        ]
        let mockNet = SamplesURLMapNetworkController(fixturesByFilename: fixtureMap)
        let cache = AGUIBlockCache(directoryURL: nil)
        let resolver = AGUIBlockResolver(cache: cache)

        let importResult = await resolver.resolveAll(doc.imports, networkController: mockNet)
        XCTAssertTrue(importResult.errors.isEmpty, "Import errors: \(importResult.errors)")
        XCTAssertFalse(importResult.resolved.styles.isEmpty)
        XCTAssertFalse(importResult.resolved.actions.isEmpty)
        XCTAssertNotNil(importResult.resolved.blocks["driver-badge"])

        let prefetchResult = await resolver.resolveAll(doc.prefetch, networkController: mockNet)
        XCTAssertTrue(prefetchResult.errors.isEmpty, "Prefetch errors: \(prefetchResult.errors)")
        XCTAssertNotNil(prefetchResult.resolved.screens["trip-receipt"])
        XCTAssertEqual(mockNet.requestCount, 4)

        // Second resolution should hit immutable cache with 0 additional network calls
        let warmImportResult = await resolver.resolveAll(doc.imports, networkController: mockNet)
        let warmPrefetchResult = await resolver.resolveAll(doc.prefetch, networkController: mockNet)
        XCTAssertTrue(warmImportResult.errors.isEmpty)
        XCTAssertTrue(warmPrefetchResult.errors.isEmpty)
        XCTAssertEqual(mockNet.requestCount, 4)

        let headerTokens = try XCTUnwrap(cache.cachedBlocksHeaderValue())
        XCTAssertTrue(headerTokens.contains("taxi-theme@1"))
        XCTAssertTrue(headerTokens.contains("trip-receipt@1"))

        // Merge resolved blocks into the document and verify zero unknowns across merged screens/blocks/actions
        var merged = doc.applyingResolvedBlocks(importResult.resolved)
        merged = merged.applyingResolvedBlocks(prefetchResult.resolved)
        XCTAssertNotNil(merged.screens["trip-receipt"])
        XCTAssertNotNil(merged.blocks["driver-badge"])
        assertZeroUnknowns(in: merged, fileName: "taxi-v04-app+blocks")
    }

    private func assertZeroUnknowns(in document: AGUIDocument, fileName: String) {
        func checkActions(_ actions: [AGUIAction]) {
            for action in actions {
                switch action {
                case .unknown(let type):
                    XCTFail("Unknown action '\(type)' in \(fileName)")
                case .sequence(let nested), .animate(_, let nested), .startTimer(_, _, _, let nested):
                    checkActions(nested)
                case .httpRequest(_, _, _, _, _, _, _, _, _, _, _, let onSuccess, let onError):
                    if let onSuccess { checkActions(onSuccess) }
                    if let onError { checkActions(onError) }
                case .callback(_, _, _, _, _, _, _, _, _, _, let onSuccess, let onError):
                    if let onSuccess { checkActions(onSuccess) }
                    if let onError { checkActions(onError) }
                case .alert(_, _, let buttons):
                    if let buttons {
                        for btn in buttons { checkActions(btn.actions) }
                    }
                case .confirm(_, _, _, _, _, let onConfirm, let onCancel):
                    checkActions(onConfirm)
                    if let onCancel { checkActions(onCancel) }
                case .requestPermission(_, _, let onGranted, let onDenied):
                    if let onGranted { checkActions(onGranted) }
                    if let onDenied { checkActions(onDenied) }
                case .fetchCurrentLocation(_, let onSuccess, let onError):
                    if let onSuccess { checkActions(onSuccess) }
                    if let onError { checkActions(onError) }
                default:
                    break
                }
            }
        }

        func checkNode(_ node: AGUINode) {
            if let onTap = node.onTap { checkActions(onTap) }
            if let menu = node.contextMenu {
                for item in menu { checkActions(item.actions) }
            }
            if let tooltip = node.longPressTooltip {
                for item in tooltip.actions { checkActions(item.actions) }
            }
            switch node.kind {
            case .unknown(let type):
                XCTFail("Unknown node '\(type)' in \(fileName)")
            case .vstack(_, _, let children),
                 .hstack(_, _, let children),
                 .zstack(_, let children),
                 .scroll(_, _, let children):
                children.forEach(checkNode)
            case .list(_, _, _, let template, let empty, _, _, _, _, let onItemTap, let leading, let trailing):
                checkNode(template)
                if let empty { checkNode(empty) }
                if let onItemTap { checkActions(onItemTap) }
                leading?.forEach { checkActions($0.actions) }
                trailing?.forEach { checkActions($0.actions) }
            case .drawer(_, _, _, _, _, _, _, _, let bg, let footer, let children):
                if let bg { checkNode(bg) }
                if let footer { checkNode(footer) }
                children.forEach(checkNode)
            case .button(_, _, let actions, _):
                checkActions(actions)
            case .textField(_, _, _, _, _, _, _, _, _, _, _, let onSubmit):
                if let onSubmit { checkActions(onSubmit) }
            case .tabs(_, let tabs):
                for tab in tabs {
                    if let node = tab.node { checkNode(node) }
                    if case .node(let shellNode) = tab.shell { checkNode(shellNode) }
                }
            case .remoteSlot(_, _, _, _, let shell, _):
                if case .node(let shellNode) = shell { checkNode(shellNode) }
            case .blockRef(_, _, let fallback):
                if let fallback { checkNode(fallback) }
            default:
                break
            }
            if let onRefresh = node.onRefresh {
                checkActions(onRefresh)
            }
        }

        func checkBindings(_ bindings: [AGUIBinding]) {
            for binding in bindings {
                if case .unknown(let type) = binding {
                    XCTFail("Unknown binding '\(type)' in \(fileName)")
                }
            }
        }

        checkNode(document.root)
        checkBindings(document.bindings)
        for (_, blockNode) in document.blocks {
            checkNode(blockNode)
        }
        for (_, macroActions) in document.actions {
            checkActions(macroActions)
        }
        if let lc = document.lifecycle {
            checkActions(lc.onMount)
            checkActions(lc.willActivate)
            checkActions(lc.willDeactivate)
        }
        for (_, screen) in document.screens {
            checkNode(screen.root)
            checkBindings(screen.bindings)
            if let lc = screen.lifecycle {
                checkActions(lc.onMount)
                checkActions(lc.willActivate)
                checkActions(lc.willDeactivate)
            }
        }
    }
}

private final class SamplesURLMapNetworkController: AGUINetworkControlling, @unchecked Sendable {
    private let lock = NSLock()
    private let fixturesByFilename: [String: Data]
    private var count = 0

    init(fixturesByFilename: [String: Data]) {
        self.fixturesByFilename = fixturesByFilename
    }

    var requestCount: Int {
        lock.withLock { count }
    }

    func send(_ request: AGUINetworkRequest) async throws -> AGUINetworkResponse {
        lock.withLock { count += 1 }
        guard let url = URL(string: request.url),
              let data = fixturesByFilename[url.lastPathComponent] else {
            throw AGUINetworkError.invalidResponse
        }
        return AGUINetworkResponse(data: data, statusCode: 200, headers: ["ETag": "\"fixture-\(url.lastPathComponent)\""])
    }
}

private final class SamplesMockNetworkController: AGUINetworkControlling, @unchecked Sendable {
    private let lock = NSLock()
    private var nextResult: Result<AGUINetworkResponse, Error> = .failure(AGUINetworkError.invalidResponse)
    private var recordedLastRequest: AGUINetworkRequest?

    var lastRequest: AGUINetworkRequest? {
        lock.withLock { recordedLastRequest }
    }

    func setResult(_ result: Result<AGUINetworkResponse, Error>) {
        lock.withLock { nextResult = result }
    }

    func send(_ request: AGUINetworkRequest) async throws -> AGUINetworkResponse {
        let result = lock.withLock {
            recordedLastRequest = request
            return nextResult
        }
        return try result.get()
    }
}
