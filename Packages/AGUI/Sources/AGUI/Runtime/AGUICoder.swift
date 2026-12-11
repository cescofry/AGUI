import Foundation

public enum AGUIError: LocalizedError {
    case invalidUTF8
    case decodingFailed(Error)

    public var errorDescription: String? {
        switch self {
        case .invalidUTF8:
            return "The AGUI payload could not be read as UTF-8 text."
        case .decodingFailed(let underlying):
            return "Invalid AGUI JSON payload: \(underlying.localizedDescription)"
        }
    }
}

/// Convenience JSON encoder/decoder for AGUI documents.
public enum AGUICoder {
    public static func decode(_ data: Data) throws -> AGUIDocument {
        do {
            return try JSONDecoder().decode(AGUIDocument.self, from: data)
        } catch {
            throw AGUIError.decodingFailed(error)
        }
    }

    public static func decode(_ jsonString: String) throws -> AGUIDocument {
        guard let data = jsonString.data(using: .utf8) else {
            throw AGUIError.invalidUTF8
        }
        return try decode(data)
    }

    public static func encode(_ document: AGUIDocument, prettyPrinted: Bool = true) throws -> Data {
        let encoder = JSONEncoder()
        if prettyPrinted {
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        }
        return try encoder.encode(document)
    }
}
