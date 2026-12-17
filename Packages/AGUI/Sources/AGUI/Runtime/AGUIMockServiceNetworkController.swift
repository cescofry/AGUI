import Foundation
#if canImport(JavaScriptCore)
import JavaScriptCore
#endif

/// In-process `AGUINetworkControlling` interceptor that routes matching requests to declarative
/// `document.mockServices` handlers (with isolated, persistent per-mini-app `serverState` and
/// simulated latency), while passing all non-matching requests straight through to `fallback`.
public final class AGUIMockServiceNetworkController: AGUINetworkControlling, @unchecked Sendable {
    public let endpoints: [AGUIMockServiceEndpoint]
    public let fallback: any AGUINetworkControlling
    public let eventHandler: (@Sendable (AGUINetworkLogEntry) -> Void)?

    private let lock = NSLock()
    private var serverState: [String: AGUIValue]

    #if canImport(JavaScriptCore)
    private let context: JSContext?
    private var runner: JSValue? = nil
    private var lastUnhandledException: String?
    #endif

    public init(
        endpoints: [AGUIMockServiceEndpoint],
        initialState: [String: AGUIValue] = [:],
        fallback: any AGUINetworkControlling = AGUINetworkController.shared,
        eventHandler: (@Sendable (AGUINetworkLogEntry) -> Void)? = nil
    ) {
        self.endpoints = endpoints
        self.serverState = initialState
        self.fallback = fallback
        self.eventHandler = eventHandler

        #if canImport(JavaScriptCore)
        let vm = JSVirtualMachine()
        let ctx: JSContext? = JSContext(virtualMachine: vm)
        self.context = ctx
        if let ctx {
            ctx.exceptionHandler = { [weak self] _, exception in
                self?.lastUnhandledException = exception?.toString() ?? "Unknown mock service exception"
            }
            ctx.evaluateScript(Self.bootstrapScript)
            self.runner = ctx.objectForKeyedSubscript("__aguiRunMock")
        }
        #endif
    }

    /// Snapshot of the current in-memory mock server state (primarily for diagnostics and testing).
    public var currentServerState: [String: AGUIValue] {
        lock.withLock { serverState }
    }

    /// Wraps `fallback` with a document-scoped mock service interceptor when `document.mockServices` is non-empty
    /// and `fallback` is not already an `AGUIMockServiceNetworkController`.
    public static func wrapIfNeeded(
        document: AGUIDocument,
        fallback: any AGUINetworkControlling
    ) -> any AGUINetworkControlling {
        guard !document.mockServices.isEmpty,
              !(fallback is AGUIMockServiceNetworkController) else {
            return fallback
        }
        return AGUIMockServiceNetworkController(
            endpoints: document.mockServices,
            initialState: document.mockServerState,
            fallback: fallback
        )
    }

    /// Matches a URL path (e.g. `"/trips/42/status"`) against a route pattern (e.g. `"/trips/:tripId/status"`).
    /// Returns captured path parameters on match, or `nil` if the pattern does not match.
    public static func matchPath(_ path: String, against pattern: String) -> [String: String]? {
        let pathSegments = normalizedSegments(path)
        let patternSegments = normalizedSegments(pattern)

        var params: [String: String] = [:]
        var pIndex = 0
        var tIndex = 0

        while pIndex < patternSegments.count {
            let pat = patternSegments[pIndex]
            if pat == "**" {
                return params
            }
            guard tIndex < pathSegments.count else {
                return nil
            }
            let seg = pathSegments[tIndex]
            if pat.hasPrefix(":") {
                let paramName = String(pat.dropFirst())
                guard !paramName.isEmpty, !seg.isEmpty else { return nil }
                params[paramName] = seg
            } else if pat != "*" && pat != seg {
                return nil
            }
            pIndex += 1
            tIndex += 1
        }

        return tIndex == pathSegments.count ? params : nil
    }

    public func send(_ request: AGUINetworkRequest) async throws -> AGUINetworkResponse {
        guard !endpoints.isEmpty else {
            return try await fallback.send(request)
        }

        let resolvedURL: URL
        do {
            resolvedURL = try request.resolvedURL()
        } catch {
            return try await fallback.send(request)
        }

        guard let (endpoint, pathParams) = matchEndpoint(for: request, resolvedURL: resolvedURL) else {
            return try await fallback.send(request)
        }

        let startedAt = Date()
        let urlRequest = try request.buildURLRequest()
        let finalURL = urlRequest.url ?? resolvedURL
        let loggedURL = finalURL.absoluteString
        let logger = resolvedEventHandler

        if let delayMs = endpoint.delayMs, delayMs > 0 {
            try await Task.sleep(nanoseconds: UInt64(delayMs) * 1_000_000)
        }
        try Task.checkCancellation()

        let requestPayload = Self.buildJSRequestValue(
            request: request,
            urlRequest: urlRequest,
            finalURL: finalURL,
            pathParams: pathParams
        )

        let outcome = evaluateSync(script: endpoint.script, requestPayload: requestPayload)

        switch outcome {
        case .failure(let error):
            logger?(AGUINetworkLogEntry(
                method: request.method,
                url: loggedURL,
                statusCode: nil,
                duration: Date().timeIntervalSince(startedAt),
                errorMessage: error.localizedDescription
            ))
            throw error

        case .success(let mockResult):
            guard (200...299).contains(mockResult.statusCode) || mockResult.statusCode == 304 else {
                let snippet = Self.bodySnippet(from: mockResult.data)
                let httpError = AGUINetworkError.httpError(
                    statusCode: mockResult.statusCode,
                    responseBody: snippet
                )
                logger?(AGUINetworkLogEntry(
                    method: request.method,
                    url: loggedURL,
                    statusCode: mockResult.statusCode,
                    duration: Date().timeIntervalSince(startedAt),
                    errorMessage: httpError.localizedDescription
                ))
                throw httpError
            }

            logger?(AGUINetworkLogEntry(
                method: request.method,
                url: loggedURL,
                statusCode: mockResult.statusCode,
                duration: Date().timeIntervalSince(startedAt),
                errorMessage: nil
            ))

            return AGUINetworkResponse(
                data: mockResult.data,
                statusCode: mockResult.statusCode,
                headers: mockResult.headers,
                finalURL: finalURL
            )
        }
    }

    // MARK: - Private Helpers

    private var resolvedEventHandler: (@Sendable (AGUINetworkLogEntry) -> Void)? {
        if let eventHandler {
            return eventHandler
        }
        if let real = fallback as? AGUINetworkController {
            return real.eventHandler
        }
        return nil
    }

    private func matchEndpoint(
        for request: AGUINetworkRequest,
        resolvedURL: URL
    ) -> (AGUIMockServiceEndpoint, [String: String])? {
        let requestHost = resolvedURL.host?.lowercased()
        let requestPath = resolvedURL.path

        for endpoint in endpoints {
            if let expectedMethod = endpoint.method, expectedMethod != request.method {
                continue
            }
            if let expectedHost = endpoint.host, !expectedHost.isEmpty {
                guard requestHost == expectedHost.lowercased() else { continue }
            }
            if let params = Self.matchPath(requestPath, against: endpoint.pathPattern) {
                return (endpoint, params)
            }
        }
        return nil
    }

    private struct MockEvaluationOutput {
        let statusCode: Int
        let headers: [String: String]
        let data: Data
    }

    private struct MockEnvelope: Decodable {
        let hasValue: Bool?
        let error: String?
        let value: AGUIValue?
        let serverState: [String: AGUIValue]?
    }

    private func evaluateSync(
        script: String,
        requestPayload: AGUIValue
    ) -> Result<MockEvaluationOutput, AGUINetworkError> {
        lock.lock()
        defer { lock.unlock() }

        #if canImport(JavaScriptCore)
        guard let runner, !runner.isUndefined else {
            return .failure(.transportError("Mock service JavaScriptCore runtime failed to initialize."))
        }

        lastUnhandledException = nil

        guard let requestJSON = requestPayload.jsonString(sortedKeys: false),
              let stateJSON = AGUIValue.object(serverState).jsonString(sortedKeys: false) else {
            return .failure(.encodingFailed("Failed to serialize mock service request or serverState."))
        }

        let rawReturn = runner.call(withArguments: [script, requestJSON, stateJSON])

        if let exception = lastUnhandledException {
            return .failure(.transportError("Mock service error: \(exception)"))
        }

        guard let envelopeString = rawReturn?.toString(),
              let envelopeData = envelopeString.data(using: .utf8),
              let envelope = try? JSONDecoder().decode(MockEnvelope.self, from: envelopeData) else {
            return .failure(.transportError("Mock service returned an unreadable response envelope."))
        }

        if let error = envelope.error {
            return .failure(.transportError("Mock service error: \(error)"))
        }

        if let mutatedServerState = envelope.serverState {
            serverState = mutatedServerState
        }

        let returned = (envelope.hasValue == true) ? (envelope.value ?? .object([:])) : .object([:])
        return decodeMockResponse(from: returned)
        #else
        return .failure(.transportError("JavaScriptCore is unavailable on this platform."))
        #endif
    }

    private func decodeMockResponse(from returned: AGUIValue) -> Result<MockEvaluationOutput, AGUINetworkError> {
        var statusCode = 200
        var responseHeaders: [String: String] = ["Content-Type": "application/json; charset=utf-8"]
        var bodyValue: AGUIValue = returned

        if case .object(let dict) = returned, Self.isStructuredEnvelope(dict) {
            if let code = dict["status"]?.intValue {
                statusCode = code
            }
            if case .object(let headerDict) = dict["headers"] {
                for (k, v) in headerDict {
                    responseHeaders[k] = v.displayString
                }
            }
            if case .object(let nextServerState) = dict["serverState"] {
                serverState = nextServerState
            }
            bodyValue = dict["body"] ?? .object([:])
        }

        let data: Data
        if case .null = bodyValue {
            data = Data()
        } else {
            do {
                data = try bodyValue.jsonData(sortedKeys: false)
            } catch {
                return .failure(.encodingFailed("Failed to encode mock response body: \(error.localizedDescription)"))
            }
        }

        return .success(MockEvaluationOutput(statusCode: statusCode, headers: responseHeaders, data: data))
    }

    private static let envelopeAllowedKeys: Set<String> = ["status", "headers", "body", "serverState"]

    private static func isStructuredEnvelope(_ dict: [String: AGUIValue]) -> Bool {
        guard !dict.isEmpty else { return false }
        let keys = Set(dict.keys)
        guard keys.isSubset(of: envelopeAllowedKeys) else { return false }
        if dict["body"] != nil || dict["serverState"] != nil || dict["headers"] != nil {
            return true
        }
        if let status = dict["status"], status.intValue != nil {
            return true
        }
        return false
    }

    private static func normalizedSegments(_ raw: String) -> [String] {
        raw.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
    }

    private static func buildJSRequestValue(
        request: AGUINetworkRequest,
        urlRequest: URLRequest,
        finalURL: URL,
        pathParams: [String: String]
    ) -> AGUIValue {
        var queryDict: [String: AGUIValue] = [:]
        if let queryItems = URLComponents(url: finalURL, resolvingAgainstBaseURL: false)?.queryItems {
            for item in queryItems {
                let value = AGUIValue.string(item.value ?? "")
                if let existing = queryDict[item.name] {
                    if case .array(var list) = existing {
                        list.append(value)
                        queryDict[item.name] = .array(list)
                    } else {
                        queryDict[item.name] = .array([existing, value])
                    }
                } else {
                    queryDict[item.name] = value
                }
            }
        }

        var paramsDict: [String: AGUIValue] = [:]
        for (k, v) in pathParams {
            paramsDict[k] = .string(v)
        }

        var headersDict: [String: AGUIValue] = [:]
        for (k, v) in urlRequest.allHTTPHeaderFields ?? [:] {
            headersDict[k] = .string(v)
        }

        let bodyValue: AGUIValue
        if let httpBody = urlRequest.httpBody,
           let decodedBody = try? JSONDecoder().decode(AGUIValue.self, from: httpBody) {
            bodyValue = decodedBody
        } else {
            bodyValue = .object([:])
        }

        return .object([
            "method": .string(request.method.rawValue),
            "url": .string(finalURL.absoluteString),
            "path": .string(finalURL.path),
            "params": .object(paramsDict),
            "query": .object(queryDict),
            "headers": .object(headersDict),
            "body": bodyValue
        ])
    }

    private static func bodySnippet(from data: Data) -> String? {
        guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.count > 240 ? String(trimmed.prefix(240)) + "…" : trimmed
    }

    private static let bootstrapScript = """
    function __aguiRunMock(scriptSource, requestJSON, serverStateJSON) {
      try {
        var request = JSON.parse(requestJSON);
        var serverState = JSON.parse(serverStateJSON);
        var fn = new Function("request", "serverState", "'use strict';\\n" + scriptSource);
        var raw = fn(request, serverState);
        if (typeof raw === "undefined") {
          return JSON.stringify({ hasValue: false, serverState: serverState });
        }
        return JSON.stringify({ hasValue: true, value: raw, serverState: serverState });
      } catch (e) {
        var msg = (e && e.message) ? (e.name ? (e.name + ": " + e.message) : String(e.message)) : String(e);
        return JSON.stringify({ error: msg });
      }
    }
    """
}
