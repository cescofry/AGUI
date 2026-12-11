import XCTest
@testable import AGUI

final class AGUINetworkTests: XCTestCase {
    func testNetworkRequestURLResolutionAndEncoding() throws {
        let base = try XCTUnwrap(URL(string: "https://api.example.com/v1/app.json"))
        let relativeReq = AGUINetworkRequest(
            url: "screens/thanks.json?existing=1",
            baseURL: base,
            method: .get,
            parameters: [
                "brand": .string("Honda"),
                "tags": .array([.string("sedan"), .string("hybrid")]),
                "meta": .object(["year": .int(2026)]),
                "ignored": .null
            ]
        )
        let builtGET = try relativeReq.buildURLRequest(defaultHeaders: ["X-Client": "AGUI"])
        XCTAssertEqual(builtGET.httpMethod, "GET")
        XCTAssertNil(builtGET.httpBody)
        XCTAssertEqual(builtGET.value(forHTTPHeaderField: "X-Client"), "AGUI")
        XCTAssertEqual(builtGET.value(forHTTPHeaderField: "Accept"), "application/json")

        let components = try XCTUnwrap(builtGET.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) })
        XCTAssertEqual(components.host, "api.example.com")
        XCTAssertEqual(components.path, "/v1/screens/thanks.json")
        let queryItems = components.queryItems ?? []
        XCTAssertTrue(queryItems.contains(URLQueryItem(name: "existing", value: "1")))
        XCTAssertTrue(queryItems.contains(URLQueryItem(name: "brand", value: "Honda")))
        XCTAssertTrue(queryItems.contains(URLQueryItem(name: "tags", value: "sedan")))
        XCTAssertTrue(queryItems.contains(URLQueryItem(name: "tags", value: "hybrid")))
        XCTAssertTrue(queryItems.contains(URLQueryItem(name: "meta", value: #"{"year":2026}"#)))
        XCTAssertFalse(queryItems.contains(where: { $0.name == "ignored" }))

        let postReq = AGUINetworkRequest(
            url: "https://api.example.com/reports",
            method: .post,
            headers: ["x-client": "Override", "Authorization": "Bearer abc"],
            parameters: ["brand": .string("Rivian"), "missingCar": .string("R3X")]
        )
        let builtPOST = try postReq.buildURLRequest(defaultHeaders: ["X-Client": "Default"])
        XCTAssertEqual(builtPOST.httpMethod, "POST")
        XCTAssertEqual(builtPOST.value(forHTTPHeaderField: "x-client"), "Override")
        XCTAssertEqual(builtPOST.value(forHTTPHeaderField: "Content-Type"), "application/json; charset=utf-8")
        let body = try XCTUnwrap(builtPOST.httpBody)
        let decodedBody = try JSONDecoder().decode(AGUIValue.self, from: body)
        XCTAssertEqual(decodedBody.value(atPath: "brand"), .string("Rivian"))
        XCTAssertEqual(decodedBody.value(atPath: "missingCar"), .string("R3X"))

        XCTAssertThrowsError(try AGUINetworkRequest(url: "ftp://example.com/a.json").resolvedURL()) { error in
            XCTAssertEqual(error as? AGUINetworkError, .unsupportedURLScheme("ftp"))
        }
        XCTAssertThrowsError(try AGUINetworkRequest(url: "relative/only.json").resolvedURL()) { error in
            XCTAssertEqual(error as? AGUINetworkError, .invalidURL("relative/only.json"))
        }

        let decodedMethod = try JSONDecoder().decode(AGUIHTTPMethod.self, from: Data(#""post""#.utf8))
        XCTAssertEqual(decodedMethod, .post)
    }

    func testNetworkControllerFetchDocumentAndErrorHandling() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [AGUITestURLProtocol.self]
        let session = URLSession(configuration: config)

        let successPath = "/agui-test-doc-\(UUID().uuidString)"
        let errorPath = "/agui-test-error-\(UUID().uuidString)"
        let invalidJSONPath = "/agui-test-bad-json-\(UUID().uuidString)"

        AGUITestURLProtocol.register(path: successPath) { request in
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Adapted"), "yes")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Default"), "ok")
            let bodyData = AGUITestURLProtocol.bodyData(from: request)
            let bodyValue = try bodyData.flatMap { try JSONDecoder().decode(AGUIValue.self, from: $0) }
            XCTAssertEqual(bodyValue?.value(atPath: "brand"), .string("Porsche"))

            let payload = """
            {
              "schemaVersion": "0.2",
              "id": "remote-screen",
              "title": "Thanks",
              "root": { "type": "text", "text": "Received" }
            }
            """
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(payload.utf8))
        }

        AGUITestURLProtocol.register(path: errorPath) { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 503, httpVersion: nil, headerFields: nil)!
            return (response, Data("Service Unavailable".utf8))
        }

        AGUITestURLProtocol.register(path: invalidJSONPath) { request in
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data("not json".utf8))
        }

        defer {
            AGUITestURLProtocol.unregister(path: successPath)
            AGUITestURLProtocol.unregister(path: errorPath)
            AGUITestURLProtocol.unregister(path: invalidJSONPath)
        }

        let logCollector = AGUITestLogCollector()
        let controller = AGUINetworkController(
            session: session,
            defaultHeaders: ["X-Default": "ok"],
            requestAdapter: { req in
                var mutable = req
                mutable.setValue("yes", forHTTPHeaderField: "X-Adapted")
                return mutable
            },
            eventHandler: { entry in
                logCollector.append(entry)
            }
        )

        let doc = try await controller.fetchDocument(
            AGUINetworkRequest(
                url: "https://mock.agui.local\(successPath)",
                method: .post,
                parameters: ["brand": .string("Porsche")]
            )
        )
        XCTAssertEqual(doc.id, "remote-screen")
        XCTAssertEqual(doc.schemaVersion, "0.2")

        do {
            _ = try await controller.fetchDocument(AGUINetworkRequest(url: "https://mock.agui.local\(errorPath)"))
            XCTFail("Expected httpError")
        } catch let error as AGUINetworkError {
            XCTAssertEqual(error, .httpError(statusCode: 503, responseBody: "Service Unavailable"))
        }

        do {
            _ = try await controller.fetchDocument(AGUINetworkRequest(url: "https://mock.agui.local\(invalidJSONPath)"))
            XCTFail("Expected decodingFailed")
        } catch let error as AGUINetworkError {
            if case .decodingFailed = error {
                // Expected
            } else {
                XCTFail("Unexpected network error: \(error)")
            }
        }

        let entries = logCollector.entries
        XCTAssertEqual(entries.count, 3)
        XCTAssertEqual(entries[0].statusCode, 200)
        XCTAssertEqual(entries[1].statusCode, 503)
    }
}

private final class AGUITestLogCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [AGUINetworkLogEntry] = []

    var entries: [AGUINetworkLogEntry] {
        lock.withLock { storage }
    }

    func append(_ entry: AGUINetworkLogEntry) {
        lock.withLock { storage.append(entry) }
    }
}

private final class AGUITestURLProtocol: URLProtocol {
    typealias Handler = (URLRequest) throws -> (HTTPURLResponse, Data)

    private static let lock = NSLock()
    private static var handlers: [String: Handler] = [:]

    static func register(path: String, handler: @escaping Handler) {
        lock.withLock { handlers[path] = handler }
    }

    static func unregister(path: String) {
        _ = lock.withLock { handlers.removeValue(forKey: path) }
    }

    static func bodyData(from request: URLRequest) -> Data? {
        if let body = request.httpBody {
            return body
        }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        let bufferSize = 1024
        var buffer = [UInt8](repeating: 0, count: bufferSize)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: bufferSize)
            if read > 0 {
                data.append(buffer, count: read)
            } else {
                break
            }
        }
        return data.isEmpty ? nil : data
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let path = request.url?.path ?? ""
        let handler = Self.lock.withLock { Self.handlers[path] }
        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.fileDoesNotExist))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
