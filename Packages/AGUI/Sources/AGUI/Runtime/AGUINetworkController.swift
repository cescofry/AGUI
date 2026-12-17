import Foundation

/// HTTP methods supported by AGUI network requests.
public enum AGUIHTTPMethod: String, Codable, Equatable, Hashable, Sendable {
    case get = "GET"
    case post = "POST"
    case put = "PUT"
    case patch = "PATCH"
    case delete = "DELETE"

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
        guard let method = AGUIHTTPMethod(rawValue: raw) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unsupported HTTP method '\(raw)'. Expected GET, POST, PUT, PATCH, or DELETE."
            )
        }
        self = method
    }
}

/// Controls how structured `AGUINetworkRequest.parameters` are attached to the HTTP request.
public enum AGUIParameterEncoding: String, Codable, Equatable, Hashable, Sendable {
    /// Uses query parameters for GET/DELETE and a JSON body for POST/PUT/PATCH.
    case automatic
    /// Always encodes parameters into URL query items.
    case query
    /// Always encodes parameters as a JSON object body.
    case jsonBody
}

/// Errors produced while building, sending, or decoding an AGUI network request.
public enum AGUINetworkError: LocalizedError, Equatable, Sendable {
    case invalidURL(String)
    case unsupportedURLScheme(String)
    case encodingFailed(String)
    case invalidResponse
    case httpError(statusCode: Int, responseBody: String?)
    case transportError(String)
    case decodingFailed(String)

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let raw):
            return "Invalid URL: '\(raw)'."
        case .unsupportedURLScheme(let scheme):
            return "Unsupported URL scheme '\(scheme)'. Only HTTP and HTTPS are supported."
        case .encodingFailed(let message):
            return "Failed to encode network request: \(message)"
        case .invalidResponse:
            return "Received an invalid non-HTTP response from the server."
        case .httpError(let statusCode, let responseBody):
            if let responseBody, !responseBody.isEmpty {
                return "Server returned HTTP \(statusCode): \(responseBody)"
            }
            return "Server returned HTTP \(statusCode)."
        case .transportError(let message):
            return "Network request failed: \(message)"
        case .decodingFailed(let message):
            return "Failed to decode AGUI payload: \(message)"
        }
    }
}

/// Typed, structured network request used to fetch remote AGUI payloads or invoke backend endpoints.
public struct AGUINetworkRequest: Equatable, Hashable, Sendable {
    public var url: String
    public var baseURL: URL?
    public var method: AGUIHTTPMethod
    public var headers: [String: String]
    public var parameters: [String: AGUIValue]
    public var encoding: AGUIParameterEncoding
    public var timeoutInterval: TimeInterval?

    public init(
        url: String,
        baseURL: URL? = nil,
        method: AGUIHTTPMethod = .get,
        headers: [String: String] = [:],
        parameters: [String: AGUIValue] = [:],
        encoding: AGUIParameterEncoding = .automatic,
        timeoutInterval: TimeInterval? = nil
    ) {
        self.url = url
        self.baseURL = baseURL
        self.method = method
        self.headers = headers
        self.parameters = parameters
        self.encoding = encoding
        self.timeoutInterval = timeoutInterval
    }

    /// Resolves `url` (including relative URLs when `baseURL` is supplied) and validates its scheme.
    public func resolvedURL() throws -> URL {
        let trimmed = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw AGUINetworkError.invalidURL(url)
        }

        let resolved: URL
        if let baseURL, let relative = URL(string: trimmed, relativeTo: baseURL)?.absoluteURL {
            resolved = relative
        } else if let direct = URL(string: trimmed) {
            resolved = direct
        } else {
            throw AGUINetworkError.invalidURL(url)
        }

        guard let scheme = resolved.scheme?.lowercased(), !scheme.isEmpty else {
            throw AGUINetworkError.invalidURL(url)
        }
        guard scheme == "http" || scheme == "https" else {
            throw AGUINetworkError.unsupportedURLScheme(scheme)
        }
        guard resolved.host != nil else {
            throw AGUINetworkError.invalidURL(url)
        }

        return resolved
    }

    /// Resolves the effective parameter encoding for this request's HTTP method.
    public var effectiveEncoding: AGUIParameterEncoding {
        switch encoding {
        case .query:
            return .query
        case .jsonBody:
            return .jsonBody
        case .automatic:
            switch method {
            case .get, .delete:
                return .query
            case .post, .put, .patch:
                return .jsonBody
            }
        }
    }

    /// Constructs a `URLRequest` with safely encoded query parameters or JSON body and merged headers.
    public func buildURLRequest(defaultHeaders: [String: String] = [:]) throws -> URLRequest {
        var finalURL = try resolvedURL()
        var bodyData: Data?
        let parameterMode = effectiveEncoding

        if !parameters.isEmpty {
            switch parameterMode {
            case .query, .automatic:
                guard var components = URLComponents(url: finalURL, resolvingAgainstBaseURL: true) else {
                    throw AGUINetworkError.encodingFailed("Could not decompose URL '\(finalURL.absoluteString)'.")
                }
                var queryItems = components.queryItems ?? []
                for key in parameters.keys.sorted() {
                    guard let value = parameters[key] else { continue }
                    queryItems.append(contentsOf: Self.queryItems(forKey: key, value: value))
                }
                components.queryItems = queryItems.isEmpty ? nil : queryItems
                guard let builtURL = components.url else {
                    throw AGUINetworkError.encodingFailed("Could not assemble query URL for '\(finalURL.absoluteString)'.")
                }
                finalURL = builtURL

            case .jsonBody:
                do {
                    bodyData = try AGUIValue.object(parameters).jsonData(sortedKeys: true)
                } catch {
                    throw AGUINetworkError.encodingFailed(error.localizedDescription)
                }
            }
        }

        var urlRequest = URLRequest(url: finalURL)
        urlRequest.httpMethod = method.rawValue
        if let timeoutInterval {
            urlRequest.timeoutInterval = timeoutInterval
        }
        urlRequest.httpBody = bodyData

        // Apply default headers first, then request-specific overrides (case-insensitive replacement).
        var mergedHeaders: [String: String] = [:]
        for (key, value) in defaultHeaders {
            Self.setHeader(key, value: value, in: &mergedHeaders)
        }
        for (key, value) in headers {
            Self.setHeader(key, value: value, in: &mergedHeaders)
        }
        if !Self.containsHeader("Accept", in: mergedHeaders) {
            mergedHeaders["Accept"] = "application/json"
        }
        if bodyData != nil, !Self.containsHeader("Content-Type", in: mergedHeaders) {
            mergedHeaders["Content-Type"] = "application/json; charset=utf-8"
        }
        for (key, value) in mergedHeaders {
            urlRequest.setValue(value, forHTTPHeaderField: key)
        }

        return urlRequest
    }

    private static func queryItems(forKey key: String, value: AGUIValue) -> [URLQueryItem] {
        switch value {
        case .null:
            return []
        case .string, .int, .double, .bool:
            return [URLQueryItem(name: key, value: value.displayString)]
        case .array(let elements):
            return elements.compactMap { element -> URLQueryItem? in
                guard !element.isNull else { return nil }
                return URLQueryItem(name: key, value: element.displayString)
            }
        case .object:
            guard let json = value.jsonString(sortedKeys: true) else { return [] }
            return [URLQueryItem(name: key, value: json)]
        }
    }

    private static func containsHeader(_ name: String, in headers: [String: String]) -> Bool {
        headers.keys.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
    }

    private static func setHeader(_ name: String, value: String, in headers: inout [String: String]) {
        if let existingKey = headers.keys.first(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
            headers.removeValue(forKey: existingKey)
        }
        headers[name] = value
    }
}

/// Successful HTTP response returned by `AGUINetworkControlling`.
public struct AGUINetworkResponse: Equatable, Sendable {
    public var data: Data
    public var statusCode: Int
    public var headers: [String: String]
    public var finalURL: URL?

    public init(
        data: Data,
        statusCode: Int,
        headers: [String: String] = [:],
        finalURL: URL? = nil
    ) {
        self.data = data
        self.statusCode = statusCode
        self.headers = headers
        self.finalURL = finalURL
    }
}

/// Diagnostic log entry emitted by `AGUINetworkController` for inspection and debugging.
public struct AGUINetworkLogEntry: Equatable, Identifiable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let method: AGUIHTTPMethod
    public let url: String
    public let statusCode: Int?
    public let duration: TimeInterval
    public let errorMessage: String?

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        method: AGUIHTTPMethod,
        url: String,
        statusCode: Int? = nil,
        duration: TimeInterval,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.timestamp = timestamp
        self.method = method
        self.url = url
        self.statusCode = statusCode
        self.duration = duration
        self.errorMessage = errorMessage
    }
}

/// Protocol abstracting network execution so host apps and unit tests can supply custom transport or mocks.
public protocol AGUINetworkControlling: Sendable {
    func send(_ request: AGUINetworkRequest) async throws -> AGUINetworkResponse
    func fetchDocument(_ request: AGUINetworkRequest) async throws -> AGUIDocument
}

public extension AGUINetworkControlling {
    func fetchDocument(_ request: AGUINetworkRequest) async throws -> AGUIDocument {
        let response = try await send(request)
        do {
            return try AGUICoder.decode(response.data)
        } catch {
            throw AGUINetworkError.decodingFailed(error.localizedDescription)
        }
    }
}

/// Default `URLSession`-backed network controller for AGUI remote payloads and API requests.
public final class AGUINetworkController: AGUINetworkControlling, Sendable {
    public static let shared = AGUINetworkController()

    public let session: URLSession
    public let defaultHeaders: [String: String]
    public let requestAdapter: (@Sendable (URLRequest) async throws -> URLRequest)?
    public let eventHandler: (@Sendable (AGUINetworkLogEntry) -> Void)?

    public init(
        session: URLSession = .shared,
        defaultHeaders: [String: String] = [:],
        requestAdapter: (@Sendable (URLRequest) async throws -> URLRequest)? = nil,
        eventHandler: (@Sendable (AGUINetworkLogEntry) -> Void)? = nil
    ) {
        self.session = session
        self.defaultHeaders = defaultHeaders
        self.requestAdapter = requestAdapter
        self.eventHandler = eventHandler
    }

    public func send(_ request: AGUINetworkRequest) async throws -> AGUINetworkResponse {
        let startedAt = Date()
        var loggedURL = request.url

        do {
            var urlRequest = try request.buildURLRequest(defaultHeaders: defaultHeaders)
            if let adapter = requestAdapter {
                urlRequest = try await adapter(urlRequest)
            }
            if let absolute = urlRequest.url?.absoluteString {
                loggedURL = absolute
            }

            let data: Data
            let rawResponse: URLResponse
            do {
                (data, rawResponse) = try await session.data(for: urlRequest)
            } catch is CancellationError {
                throw CancellationError()
            } catch let urlError as URLError where urlError.code == .cancelled {
                throw CancellationError()
            } catch {
                throw AGUINetworkError.transportError(error.localizedDescription)
            }

            guard let httpResponse = rawResponse as? HTTPURLResponse else {
                throw AGUINetworkError.invalidResponse
            }

            var responseHeaders: [String: String] = [:]
            for (rawKey, rawValue) in httpResponse.allHeaderFields {
                responseHeaders[String(describing: rawKey)] = String(describing: rawValue)
            }

            guard (200...299).contains(httpResponse.statusCode) || httpResponse.statusCode == 304 else {
                let bodySnippet: String?
                if !data.isEmpty, let text = String(data: data, encoding: .utf8) {
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    bodySnippet = trimmed.count > 240 ? String(trimmed.prefix(240)) + "…" : trimmed
                } else {
                    bodySnippet = nil
                }
                let error = AGUINetworkError.httpError(
                    statusCode: httpResponse.statusCode,
                    responseBody: bodySnippet
                )
                eventHandler?(AGUINetworkLogEntry(
                    method: request.method,
                    url: loggedURL,
                    statusCode: httpResponse.statusCode,
                    duration: Date().timeIntervalSince(startedAt),
                    errorMessage: error.localizedDescription
                ))
                throw error
            }

            eventHandler?(AGUINetworkLogEntry(
                method: request.method,
                url: loggedURL,
                statusCode: httpResponse.statusCode,
                duration: Date().timeIntervalSince(startedAt),
                errorMessage: nil
            ))

            return AGUINetworkResponse(
                data: data,
                statusCode: httpResponse.statusCode,
                headers: responseHeaders,
                finalURL: httpResponse.url
            )
        } catch let cancellation as CancellationError {
            throw cancellation
        } catch let networkError as AGUINetworkError {
            if case .httpError = networkError {
                // Already emitted above with status code.
            } else {
                eventHandler?(AGUINetworkLogEntry(
                    method: request.method,
                    url: loggedURL,
                    statusCode: nil,
                    duration: Date().timeIntervalSince(startedAt),
                    errorMessage: networkError.localizedDescription
                ))
            }
            throw networkError
        } catch {
            let wrapped = AGUINetworkError.transportError(error.localizedDescription)
            eventHandler?(AGUINetworkLogEntry(
                method: request.method,
                url: loggedURL,
                statusCode: nil,
                duration: Date().timeIntervalSince(startedAt),
                errorMessage: wrapped.localizedDescription
            ))
            throw wrapped
        }
    }
}
