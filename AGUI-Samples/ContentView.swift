import Observation
import SwiftUI
import UniformTypeIdentifiers
import AGUI

struct ContentView: View {
    @State private var library = PayloadLibraryStore()
    @State private var activePayload: SavedPayload?
    @State private var isShowingURLSheet = false
    @State private var isShowingFileImporter = false
    @State private var isSelecting = false
    @State private var selectedPayloadIDs: Set<String> = []
    @State private var isConfirmingBulkDelete = false
    @State private var errorMessage: String?

    private let columns = [
        GridItem(.adaptive(minimum: 160, maximum: 240), spacing: 16)
    ]

    private var deletablePayloadIDs: Set<String> {
        Set(library.payloads.filter { !$0.isBundled }.map(\.id))
    }

    private var allDeletableSelected: Bool {
        !deletablePayloadIDs.isEmpty && selectedPayloadIDs.isSuperset(of: deletablePayloadIDs)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(library.payloads) { payload in
                        let isSelected = selectedPayloadIDs.contains(payload.id)
                        Button {
                            if isSelecting {
                                toggleSelection(for: payload)
                            } else {
                                activePayload = payload
                            }
                        } label: {
                            PayloadCardView(
                                payload: payload,
                                isSelecting: isSelecting,
                                isSelected: isSelected
                            )
                        }
                        .buttonStyle(.plain)
                        .disabled(isSelecting && payload.isBundled)
                        .contextMenu {
                            if !isSelecting {
                                if !payload.document.permissions.isEmpty {
                                    Button("Reset Permissions", systemImage: "hand.raised.slash") {
                                        AGUIPermissionManager.shared.resetPermissions(for: payload.document.id)
                                    }
                                }
                                if !payload.isBundled {
                                    Button("Select to Delete", systemImage: "checkmark.circle") {
                                        withAnimation(.snappy(duration: 0.25)) {
                                            isSelecting = true
                                            selectedPayloadIDs = [payload.id]
                                        }
                                    }
                                    Button("Delete Payload", systemImage: "trash", role: .destructive) {
                                        library.delete(payload)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
            .navigationTitle(isSelecting ? selectionTitle : "AGUI Payloads")
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isSelecting {
                    selectionActionBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .toolbar {
                if isSelecting {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") {
                            exitSelectionMode()
                        }
                    }
                    ToolbarItem(placement: .primaryAction) {
                        Button(allDeletableSelected ? "Deselect All" : "Select All") {
                            withAnimation(.snappy(duration: 0.2)) {
                                if allDeletableSelected {
                                    selectedPayloadIDs.removeAll()
                                } else {
                                    selectedPayloadIDs = deletablePayloadIDs
                                }
                            }
                        }
                        .disabled(deletablePayloadIDs.isEmpty)
                    }
                } else {
                    if library.hasUserPayloads {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Select") {
                                withAnimation(.snappy(duration: 0.25)) {
                                    selectedPayloadIDs.removeAll()
                                    isSelecting = true
                                }
                            }
                        }
                    }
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
            }
            .confirmationDialog(
                deleteConfirmationTitle,
                isPresented: $isConfirmingBulkDelete,
                titleVisibility: .visible
            ) {
                Button(deleteButtonTitle, role: .destructive) {
                    performBulkDelete()
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Bundled samples are kept. Selected imported payloads will be removed from this device.")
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

    private var selectionTitle: String {
        selectedPayloadIDs.isEmpty ? "Select Payloads" : "\(selectedPayloadIDs.count) Selected"
    }

    private var deleteButtonTitle: String {
        let count = selectedPayloadIDs.count
        return count <= 1 ? "Delete" : "Delete (\(count))"
    }

    private var deleteConfirmationTitle: String {
        let count = selectedPayloadIDs.count
        return count == 1 ? "Delete 1 Loaded Payload?" : "Delete \(count) Loaded Payloads?"
    }

    private var selectionActionBar: some View {
        HStack(spacing: 12) {
            Text(selectedPayloadIDs.isEmpty ? "Tap loaded payloads to select" : "\(selectedPayloadIDs.count) selected")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            Spacer()
            Button(role: .destructive) {
                isConfirmingBulkDelete = true
            } label: {
                Label(deleteButtonTitle, systemImage: "trash")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.borderedProminent)
            .tint(.red)
            .disabled(selectedPayloadIDs.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(.bar)
        .overlay(alignment: .top) {
            Divider()
        }
    }

    private func toggleSelection(for payload: SavedPayload) {
        guard !payload.isBundled else { return }
        withAnimation(.snappy(duration: 0.18)) {
            if selectedPayloadIDs.contains(payload.id) {
                selectedPayloadIDs.remove(payload.id)
            } else {
                selectedPayloadIDs.insert(payload.id)
            }
        }
    }

    private func performBulkDelete() {
        let idsToDelete = selectedPayloadIDs
        withAnimation(.snappy(duration: 0.25)) {
            library.delete(ids: idsToDelete)
            selectedPayloadIDs.removeAll()
            isSelecting = false
        }
    }

    private func exitSelectionMode() {
        withAnimation(.snappy(duration: 0.25)) {
            selectedPayloadIDs.removeAll()
            isSelecting = false
        }
    }
}

private struct PayloadCardView: View {
    let payload: SavedPayload
    var isSelecting: Bool = false
    var isSelected: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: payload.document.icon ?? "rectangle.3.group.fill")
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .frame(width: 40, height: 40)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))

                Spacer()

                if isSelecting {
                    if payload.isBundled {
                        Label("Bundled", systemImage: "lock.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.gray.opacity(0.14), in: Capsule())
                    } else {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    }
                } else {
                    Label(payload.source.badgeLabel, systemImage: payload.source.systemImage)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.gray.opacity(0.14), in: Capsule())
                }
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
                .strokeBorder(
                    isSelecting && isSelected ? Color.accentColor : Color.gray.opacity(0.2),
                    lineWidth: isSelecting && isSelected ? 2.5 : 1
                )
        )
        .opacity(isSelecting && payload.isBundled ? 0.55 : 1.0)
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
final class MiniAppSession {
    var networkEntries: [AGUINetworkLogEntry] = []
    var jsEntries: [AGUIJavaScriptLogEntry] = []
    var toastMessage: String?

    @ObservationIgnored lazy var networkController: AGUINetworkController = {
        AGUINetworkController(
            eventHandler: { [weak self] entry in
                Task { @MainActor [weak self] in
                    self?.recordNetwork(entry)
                }
            }
        )
    }()

    @ObservationIgnored lazy var actionRegistry: AGUIActionRegistry = {
        let registry = AGUIActionRegistry()
        registry.register("pingHost") { [weak self] context in
            let message = context.payload["message"]?.displayString ?? "Custom action triggered!"
            context.state.set("status", to: .string("Host received: \(message)"))
            self?.toastMessage = message
        }
        registry.onUnhandled { [weak self] context in
            self?.toastMessage = "Unhandled custom action: \(context.actionName)"
        }
        return registry
    }()

    func recordNetwork(_ entry: AGUINetworkLogEntry) {
        networkEntries.insert(entry, at: 0)
        if networkEntries.count > 50 {
            networkEntries.removeLast(networkEntries.count - 50)
        }
    }

    func recordJS(_ entry: AGUIJavaScriptLogEntry) {
        jsEntries.insert(entry, at: 0)
        if jsEntries.count > 100 {
            jsEntries.removeLast(jsEntries.count - 100)
        }
    }

    func clearNetwork() {
        networkEntries.removeAll()
    }

    func clearJS() {
        jsEntries.removeAll()
    }
}

/// Isolated mini-app host with its own `AGUINavigationContainer`, network + JS diagnostics, and isolated state.
private struct PayloadMiniAppView: View {
    let payload: SavedPayload
    let onClose: () -> Void

    @State private var isShowingInspector = false
    @State private var session = MiniAppSession()

    private var sourceURL: URL? {
        if case .url(let raw) = payload.source {
            return URL(string: raw)
        }
        return nil
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            AGUINavigationContainer(
                document: payload.document,
                sourceURL: sourceURL,
                networkController: session.networkController,
                actionRegistry: session.actionRegistry,
                onJavaScriptLog: { entry in
                    session.recordJS(entry)
                },
                onDismiss: onClose
            ) {
                Button("Inspect", systemImage: "curlybraces") {
                    isShowingInspector = true
                }
            }

            if let toast = session.toastMessage {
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
                    session.toastMessage = nil
                }
            }
        }
        .sheet(isPresented: $isShowingInspector) {
            PayloadInspectorSheet(
                document: payload.document,
                rawJSON: payload.rawJSON,
                session: session,
                permissionManager: .shared
            )
        }
    }
}

#Preview {
    ContentView()
}
