import Observation
import SwiftUI
import UniformTypeIdentifiers
import AGUI

struct ContentView: View {
    @State private var library = PayloadLibraryStore()
    @State private var activePayload: SavedPayload?
    @State private var isShowingURLSheet = false
    @State private var isShowingFileImporter = false
    @State private var errorMessage: String?

    private let columns = [
        GridItem(.adaptive(minimum: 160, maximum: 240), spacing: 16)
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(library.payloads) { payload in
                        Button {
                            activePayload = payload
                        } label: {
                            PayloadCardView(payload: payload)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if !payload.isBundled {
                                Button("Delete Payload", systemImage: "trash", role: .destructive) {
                                    library.delete(payload)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle("AGUI Payloads")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Load from URL…", systemImage: "link") {
                            isShowingURLSheet = true
                        }
                        Button("Import JSON File…", systemImage: "doc.badge.plus") {
                            isShowingFileImporter = true
                        }
                    } label: {
                        Label("Add Payload", systemImage: "plus")
                    }
                }
            }
            .sheet(isPresented: $isShowingURLSheet) {
                ImportPayloadURLSheet { urlString in
                    _ = try await library.importFromURL(urlString)
                }
            }
            .fileImporter(
                isPresented: $isShowingFileImporter,
                allowedContentTypes: [.json],
                allowsMultipleSelection: false
            ) { result in
                switch result {
                case .success(let urls):
                    guard let fileURL = urls.first else { return }
                    do {
                        _ = try library.importFromFile(at: fileURL)
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                case .failure(let error):
                    errorMessage = error.localizedDescription
                }
            }
            .alert(
                "Unable to Load Payload",
                isPresented: Binding(
                    get: { errorMessage != nil },
                    set: { if !$0 { errorMessage = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage ?? "")
            }
        }
        #if os(iOS)
        .fullScreenCover(item: $activePayload) { payload in
            PayloadMiniAppView(payload: payload) {
                activePayload = nil
            }
        }
        #else
        .sheet(item: $activePayload) { payload in
            PayloadMiniAppView(payload: payload) {
                activePayload = nil
            }
            .frame(minWidth: 520, minHeight: 680)
        }
        #endif
    }
}

private struct PayloadCardView: View {
    let payload: SavedPayload

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: payload.document.icon ?? "rectangle.3.group.fill")
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .frame(width: 40, height: 40)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))

                Spacer()

                Label(payload.source.badgeLabel, systemImage: payload.source.systemImage)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.gray.opacity(0.14), in: Capsule())
            }

            Text(payload.document.title)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(2)

            if let description = payload.document.description, !description.isEmpty {
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            Spacer(minLength: 4)

            HStack {
                Text("schema v\(payload.document.schemaVersion)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                if !payload.document.screens.isEmpty {
                    Spacer()
                    Text("\(payload.document.screens.count + 1) screens")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 165, alignment: .topLeading)
        .background(cardBackgroundColor, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(Color.gray.opacity(0.2), lineWidth: 1)
        )
    }

    private var cardBackgroundColor: Color {
        #if canImport(UIKit)
        Color(uiColor: .secondarySystemBackground)
        #elseif canImport(AppKit)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color.gray.opacity(0.12)
        #endif
    }
}

@MainActor
@Observable
private final class MiniAppNetworkLogStore {
    var entries: [AGUINetworkLogEntry] = []

    func record(_ entry: AGUINetworkLogEntry) {
        entries.insert(entry, at: 0)
        if entries.count > 50 {
            entries.removeLast(entries.count - 50)
        }
    }
}

/// Isolated mini-app host with its own `AGUINavigationContainer`, network diagnostics, and state.
private struct PayloadMiniAppView: View {
    let payload: SavedPayload
    let onClose: () -> Void

    @State private var hostToastMessage: String?
    @State private var isShowingInspector = false
    @State private var networkLogs = MiniAppNetworkLogStore()

    private var sourceURL: URL? {
        if case .url(let raw) = payload.source {
            return URL(string: raw)
        }
        return nil
    }

    private var networkController: AGUINetworkController {
        let logStore = networkLogs
        return AGUINetworkController(
            eventHandler: { entry in
                Task { @MainActor in
                    logStore.record(entry)
                }
            }
        )
    }

    private var actionRegistry: AGUIActionRegistry {
        let registry = AGUIActionRegistry()
        registry.register("pingHost") { context in
            let message = context.payload["message"]?.displayString ?? "Custom action triggered!"
            context.state.set("status", to: .string("Host received: \(message)"))
            hostToastMessage = message
        }
        registry.onUnhandled { context in
            hostToastMessage = "Unhandled custom action: \(context.actionName)"
        }
        return registry
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            AGUINavigationContainer(
                document: payload.document,
                sourceURL: sourceURL,
                networkController: networkController,
                actionRegistry: actionRegistry,
                onDismiss: onClose
            ) {
                Button("Inspect", systemImage: "curlybraces") {
                    isShowingInspector = true
                }
            }

            if let toast = hostToastMessage {
                HStack(spacing: 8) {
                    Image(systemName: "bolt.circle.fill")
                    Text(toast)
                        .font(.footnote.weight(.medium))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(.black.opacity(0.82), in: Capsule())
                .padding(.bottom, 16)
                .onTapGesture {
                    hostToastMessage = nil
                }
            }
        }
        .sheet(isPresented: $isShowingInspector) {
            PayloadInspectorSheet(
                rawJSON: payload.rawJSON,
                networkEntries: networkLogs.entries
            )
        }
    }
}

private struct PayloadInspectorSheet: View {
    enum Tab: String, CaseIterable {
        case json = "JSON"
        case network = "Network"
    }

    let rawJSON: String
    let networkEntries: [AGUINetworkLogEntry]

    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab: Tab = .json

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Inspector", selection: $selectedTab) {
                    ForEach(Tab.allCases, id: \.self) { tab in
                        Text(tab == .network && !networkEntries.isEmpty ? "Network (\(networkEntries.count))" : tab.rawValue)
                            .tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding()

                switch selectedTab {
                case .json:
                    ScrollView {
                        Text(rawJSON)
                            .font(.system(.caption, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(16)
                            .textSelection(.enabled)
                    }

                case .network:
                    if networkEntries.isEmpty {
                        ContentUnavailableView(
                            "No Network Requests Yet",
                            systemImage: "network",
                            description: Text("Remote payload fetches triggered by this mini-app appear here.")
                        )
                    } else {
                        List(networkEntries) { entry in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(entry.method.rawValue)
                                        .font(.caption.monospaced().weight(.bold))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(Color.accentColor.opacity(0.15), in: RoundedRectangle(cornerRadius: 4))
                                    if let code = entry.statusCode {
                                        Text("HTTP \(code)")
                                            .font(.caption.monospaced().weight(.semibold))
                                            .foregroundStyle((200...299).contains(code) ? .green : .red)
                                    }
                                    Spacer()
                                    Text(String(format: "%.0f ms", entry.duration * 1000))
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Text(entry.url)
                                    .font(.caption.monospaced())
                                    .lineLimit(2)
                                if let errorMessage = entry.errorMessage {
                                    Text(errorMessage)
                                        .font(.caption2)
                                        .foregroundStyle(.red)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
            }
            .navigationTitle("Payload Inspector")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct ImportPayloadURLSheet: View {
    let onImport: (String) async throws -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var urlText = ""
    @State private var isLoading = false
    @State private var errorMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Payload JSON URL") {
                    TextField("https://example.com/app.json", text: $urlText)
                        #if os(iOS)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        #endif
                        .autocorrectionDisabled()
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .foregroundStyle(.red)
                            .font(.footnote)
                    }
                }
            }
            .navigationTitle("Load from URL")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        dismiss()
                    }
                    .disabled(isLoading)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isLoading {
                        ProgressView()
                    } else {
                        Button("Load") {
                            Task {
                                await loadPayload()
                            }
                        }
                        .disabled(urlText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }

    @MainActor
    private func loadPayload() async {
        isLoading = true
        errorMessage = nil
        do {
            try await onImport(urlText)
            dismiss()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

#Preview {
    ContentView()
}
