import XCTest
import AGUI
@testable import AGUI_Samples

/// Host app tests for `AGUI-Samples`: `PayloadLibraryStore`, bundled `showcase.json`,
/// and bundled portable skill example payloads.
/// Core `AGUI` library unit tests live in `Packages/AGUI/Tests/AGUITests/`.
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
            default:
                break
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
        if let lc = document.lifecycle {
            checkActions(lc.willActivate)
            checkActions(lc.willDeactivate)
        }
        for (_, screen) in document.screens {
            checkNode(screen.root)
            checkBindings(screen.bindings)
            if let lc = screen.lifecycle {
                checkActions(lc.willActivate)
                checkActions(lc.willDeactivate)
            }
        }
    }
}

private final class SamplesMockNetworkController: AGUINetworkControlling, @unchecked Sendable {
    private let lock = NSLock()
    private var nextResult: Result<AGUINetworkResponse, Error> = .failure(AGUINetworkError.invalidResponse)

    func setResult(_ result: Result<AGUINetworkResponse, Error>) {
        lock.withLock { nextResult = result }
    }

    func send(_ request: AGUINetworkRequest) async throws -> AGUINetworkResponse {
        let result = lock.withLock { nextResult }
        return try result.get()
    }
}
