import Foundation

/// Declarative in-process mock HTTP route definition scoped to an AGUI document.
/// Matched requests are evaluated inside an isolated `JavaScriptCore` mock service context
/// with persistent per-mini-app `serverState`, while unmatched URLs pass through to `URLSession`.
public struct AGUIMockServiceEndpoint: Codable, Equatable, Sendable {
    public var id: String?
    public var method: AGUIHTTPMethod?
    public var host: String?
    public var pathPattern: String
    public var delayMs: Int?
    public var script: String

    public init(
        id: String? = nil,
        method: AGUIHTTPMethod? = nil,
        host: String? = nil,
        pathPattern: String,
        delayMs: Int? = nil,
        script: String
    ) {
        self.id = id
        self.method = method
        self.host = host
        self.pathPattern = pathPattern
        self.delayMs = delayMs
        self.script = script
    }
}
