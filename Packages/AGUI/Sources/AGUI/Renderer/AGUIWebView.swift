import Foundation
import Observation
import SwiftUI

#if canImport(WebKit)
import WebKit
#endif
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

@Observable
final class AGUIWebViewState {
    var isLoading: Bool = false
    var estimatedProgress: Double = 0
    var pageTitle: String?
    var errorMessage: String?
}

/// Cross-platform `WKWebView` wrapper with loading progress and error/retry support.
public struct AGUIWebView: View {
    public let url: URL
    public let allowsBackForwardNavigationGestures: Bool

    @State private var state = AGUIWebViewState()
    @State private var reloadToken = UUID()

    public init(
        url: URL,
        allowsBackForwardNavigationGestures: Bool = true
    ) {
        self.url = url
        self.allowsBackForwardNavigationGestures = allowsBackForwardNavigationGestures
    }

    public var body: some View {
        ZStack(alignment: .top) {
            #if canImport(WebKit)
            AGUIPlatformWebView(
                url: url,
                allowsBackForwardNavigationGestures: allowsBackForwardNavigationGestures,
                reloadToken: reloadToken,
                state: state
            )
            #else
            ContentUnavailableView(
                "WebView Unavailable",
                systemImage: "globe",
                description: Text("WebKit is not supported on this platform.")
            )
            #endif

            if state.isLoading {
                ProgressView(value: max(state.estimatedProgress, 0.08))
                    .progressViewStyle(.linear)
                    .tint(.accentColor)
            }

            if let errorMessage = state.errorMessage {
                VStack(spacing: 12) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("Unable to Load Page")
                        .font(.headline)
                    Text(errorMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Retry") {
                        state.errorMessage = nil
                        reloadToken = UUID()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.regularMaterial)
            }
        }
    }
}

/// Inline `"webView"` node renderer with URL interpolation and default sizing.
struct AGUIWebNodeView: View {
    let url: String?
    let artifactId: String?
    let allowsBackForwardNavigationGestures: Bool?
    let style: AGUIStyle
    let artifacts: [String: AGUIArtifact]
    let store: AGUIStateStore

    private var defaultMinHeight: CGFloat? {
        if style.height == nil && style.maxHeight == nil {
            return 320
        }
        return nil
    }

    var body: some View {
        let resolvedURL = AGUILinkResolver.resolveURL(
            url: url,
            artifactId: artifactId,
            artifacts: artifacts,
            store: store
        )

        Group {
            if let resolvedURL {
                AGUIWebView(
                    url: resolvedURL,
                    allowsBackForwardNavigationGestures: allowsBackForwardNavigationGestures ?? true
                )
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "globe.badge.chevron.backward")
                        .font(.title3)
                    Text("Invalid WebView URL")
                        .font(.caption)
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(16)
                .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }
        }
        .frame(minHeight: defaultMinHeight)
    }
}

/// Full-screen WebView destination pushed or presented modally by `AGUINavigationContainer`.
struct AGUIWebDestinationView: View {
    let url: URL
    let title: String?

    @State private var state = AGUIWebViewState()
    @State private var reloadToken = UUID()

    private var navigationTitleText: String {
        if let title, !title.isEmpty {
            return title
        }
        if let pageTitle = state.pageTitle, !pageTitle.isEmpty {
            return pageTitle
        }
        return url.host ?? "Web"
    }

    var body: some View {
        ZStack(alignment: .top) {
            #if canImport(WebKit)
            AGUIPlatformWebView(
                url: url,
                allowsBackForwardNavigationGestures: true,
                reloadToken: reloadToken,
                state: state
            )
            #else
            ContentUnavailableView(
                "WebView Unavailable",
                systemImage: "globe",
                description: Text("WebKit is not supported on this platform.")
            )
            #endif

            if state.isLoading {
                ProgressView(value: max(state.estimatedProgress, 0.08))
                    .progressViewStyle(.linear)
                    .tint(.accentColor)
            }

            if let errorMessage = state.errorMessage {
                VStack(spacing: 12) {
                    Image(systemName: "wifi.exclamationmark")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("Unable to Load Page")
                        .font(.headline)
                    Text(errorMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Retry") {
                        state.errorMessage = nil
                        reloadToken = UUID()
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(.regularMaterial)
            }
        }
        .navigationTitle(navigationTitleText)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .toolbar {
            ToolbarItemGroup(placement: .automatic) {
                Button {
                    state.errorMessage = nil
                    reloadToken = UUID()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("Reload")

                Link(destination: url) {
                    Image(systemName: "safari")
                }
                .accessibilityLabel("Open in Browser")
            }
        }
    }
}

#if canImport(WebKit)

final class AGUIWebViewCoordinator: NSObject, WKNavigationDelegate {
    let state: AGUIWebViewState
    var lastLoadedURL: URL?
    var lastReloadToken: UUID?
    private var progressObservation: NSKeyValueObservation?
    private var titleObservation: NSKeyValueObservation?

    init(state: AGUIWebViewState) {
        self.state = state
    }

    func observe(_ webView: WKWebView) {
        progressObservation = webView.observe(\.estimatedProgress, options: .new) { [weak self] view, _ in
            let progress = view.estimatedProgress
            Task { @MainActor [weak self] in
                self?.state.estimatedProgress = progress
            }
        }
        titleObservation = webView.observe(\.title, options: .new) { [weak self] view, _ in
            let title = view.title
            Task { @MainActor [weak self] in
                self?.state.pageTitle = title
            }
        }
    }

    deinit {
        progressObservation?.invalidate()
        titleObservation?.invalidate()
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        Task { @MainActor [weak self] in
            self?.state.isLoading = true
            self?.state.errorMessage = nil
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let title = webView.title
        Task { @MainActor [weak self] in
            self?.state.isLoading = false
            self?.state.estimatedProgress = 1.0
            self?.state.pageTitle = title
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleError(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        handleError(error)
    }

    private func handleError(_ error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled {
            return
        }
        let message = error.localizedDescription
        Task { @MainActor [weak self] in
            self?.state.isLoading = false
            self?.state.errorMessage = message
        }
    }
}

#if canImport(UIKit)

private struct AGUIPlatformWebView: UIViewRepresentable {
    let url: URL
    let allowsBackForwardNavigationGestures: Bool
    let reloadToken: UUID
    let state: AGUIWebViewState

    func makeCoordinator() -> AGUIWebViewCoordinator {
        AGUIWebViewCoordinator(state: state)
    }

    func makeUIView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = allowsBackForwardNavigationGestures
        context.coordinator.observe(webView)
        context.coordinator.lastLoadedURL = url
        context.coordinator.lastReloadToken = reloadToken
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        webView.allowsBackForwardNavigationGestures = allowsBackForwardNavigationGestures
        if context.coordinator.lastLoadedURL != url || context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastLoadedURL = url
            context.coordinator.lastReloadToken = reloadToken
            webView.load(URLRequest(url: url))
        }
    }
}

#elseif canImport(AppKit)

private struct AGUIPlatformWebView: NSViewRepresentable {
    let url: URL
    let allowsBackForwardNavigationGestures: Bool
    let reloadToken: UUID
    let state: AGUIWebViewState

    func makeCoordinator() -> AGUIWebViewCoordinator {
        AGUIWebViewCoordinator(state: state)
    }

    func makeNSView(context: Context) -> WKWebView {
        let webView = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        webView.navigationDelegate = context.coordinator
        webView.allowsBackForwardNavigationGestures = allowsBackForwardNavigationGestures
        context.coordinator.observe(webView)
        context.coordinator.lastLoadedURL = url
        context.coordinator.lastReloadToken = reloadToken
        webView.load(URLRequest(url: url))
        return webView
    }

    func updateNSView(_ webView: WKWebView, context: Context) {
        webView.allowsBackForwardNavigationGestures = allowsBackForwardNavigationGestures
        if context.coordinator.lastLoadedURL != url || context.coordinator.lastReloadToken != reloadToken {
            context.coordinator.lastLoadedURL = url
            context.coordinator.lastReloadToken = reloadToken
            webView.load(URLRequest(url: url))
        }
    }
}
#endif

#endif
