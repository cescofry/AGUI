import Foundation
import SwiftUI

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

public enum AGUIArtifactDecoder {
    /// Decodes either raw base64 or a `data:<mime>;base64,<payload>` URI into image bytes.
    public static func decodeBase64Data(_ raw: String) -> Data? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let payload: String
        if let commaIndex = trimmed.firstIndex(of: ","),
           trimmed[..<commaIndex].lowercased().contains("base64") {
            payload = String(trimmed[trimmed.index(after: commaIndex)...])
        } else {
            payload = trimmed
        }
        return Data(base64Encoded: payload, options: .ignoreUnknownCharacters)
    }

    public static func image(fromBase64 raw: String) -> Image? {
        guard let data = decodeBase64Data(raw) else { return nil }
        #if canImport(UIKit)
        guard let uiImage = UIImage(data: data) else { return nil }
        return Image(uiImage: uiImage)
        #elseif canImport(AppKit)
        guard let nsImage = NSImage(data: data) else { return nil }
        return Image(nsImage: nsImage)
        #else
        return nil
        #endif
    }
}

struct AGUIArtifactImageView: View {
    let artifactId: String?
    let systemName: String?
    let url: String?
    let contentMode: AGUIContentMode?
    let renderingMode: AGUIImageRenderingMode?
    let style: AGUIStyle
    let artifacts: [String: AGUIArtifact]
    let store: AGUIStateStore
    var scope: AGUIEvaluationScope = .empty
    let resourceBundle: Bundle

    private var shouldResizeSymbol: Bool {
        style.width != nil || style.height != nil
    }

    private var swiftUIContentMode: ContentMode {
        contentMode == .fill ? .fill : .fit
    }

    var body: some View {
        if let systemName {
            renderSymbol(name: store.interpolate(systemName, scope: scope))
        } else if let url {
            renderRemoteURL(store.interpolate(url, scope: scope), label: "image")
        } else if let artifactId, let artifact = artifacts[artifactId] {
            renderArtifact(artifact, id: artifactId)
        } else {
            missingView(label: artifactId ?? "image")
        }
    }

    @ViewBuilder
    private func renderArtifact(_ artifact: AGUIArtifact, id: String) -> some View {
        switch artifact.source {
        case .sfSymbol(let name):
            renderSymbol(name: store.interpolate(name, scope: scope))

        case .bundle(let name):
            renderBitmap(Image(name, bundle: resourceBundle))

        case .base64(let raw):
            if let decoded = AGUIArtifactDecoder.image(fromBase64: raw) {
                renderBitmap(decoded)
            } else {
                missingView(label: "Invalid base64: \(id)")
            }

        case .url(let urlString):
            renderRemoteURL(store.interpolate(urlString, scope: scope), label: id)

        case .unknown(let sourceType):
            missingView(label: "Unsupported source: \(sourceType)")
        }
    }

    @ViewBuilder
    private func renderRemoteURL(_ rawURL: String, label: String) -> some View {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty, let parsedURL = URL(string: trimmed), parsedURL.scheme != nil {
            AsyncImage(url: parsedURL) { phase in
                switch phase {
                case .empty:
                    ProgressView()
                case .success(let image):
                    renderBitmap(image)
                case .failure:
                    missingView(label: "Failed: \(label)")
                @unknown default:
                    EmptyView()
                }
            }
        } else {
            missingView(label: "Invalid URL: \(label)")
        }
    }

    @ViewBuilder
    private func renderSymbol(name: String) -> some View {
        let image = Image(systemName: name).renderingMode(renderingMode?.swiftUIRenderingMode)
        if shouldResizeSymbol {
            image
                .resizable()
                .aspectRatio(contentMode: swiftUIContentMode)
        } else {
            image
        }
    }

    @ViewBuilder
    private func renderBitmap(_ image: Image) -> some View {
        image
            .renderingMode(renderingMode?.swiftUIRenderingMode)
            .resizable()
            .aspectRatio(contentMode: swiftUIContentMode)
    }

    private func missingView(label: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: "photo.badge.exclamationmark")
                .font(.title3)
            Text(label)
                .font(.caption2)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(.secondary)
        .padding(8)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
    }
}
