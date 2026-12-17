import Observation
import SwiftUI
import UniformTypeIdentifiers
import AGUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

struct ContentView: View {
    @State private var library = PayloadLibraryStore()
    @State private var activePayload: SavedPayload?
    @State private var isShowingURLSheet = false
    @State private var isShowingQRScanner = false
    @State private var isShowingFileImporter = false
    @State private var isSelecting = false
    @State private var selectedPayloadIDs: Set<String> = []
    @State private var isConfirmingBulkDelete = false
    @State private var pendingDeepLink: AGUIDeepLinkRequest?
    @State private var isLoadingDeepLink = false
    @State private var errorMessage: String?

    private let columns = [
        GridItem(.adaptive(minimum: 160, maximum: 240), spacing: 16)
    ]

    private var deletablePayloadIDs: Set<String> {
        Set(library.userPayloads.map(\.id))
    }

    private var allDeletableSelected: Bool {
        !deletablePayloadIDs.isEmpty && selectedPayloadIDs.isSuperset(of: deletablePayloadIDs)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    // Section 1: User-installed Live & Local Apps
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("My Apps")
                                .font(.title3.weight(.bold))
                            Spacer()
                            if !library.liveURLPayloads.isEmpty && !isSelecting {
                                Text("\(library.liveURLPayloads.count) live")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if library.userPayloads.isEmpty {
                            emptyAppsCard
                        } else {
                            payloadGrid(for: library.userPayloads)
                        }
                    }

                    // Section 2: Bundled Reference Samples
                    if !library.bundledPayloads.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Built-in Samples")
                                .font(.title3.weight(.bold))
                            payloadGrid(for: library.bundledPayloads)
                        }
                    }
                }
                .padding(16)
            }
            .refreshable {
                _ = await library.refreshAllLiveApps()
            }
            .navigationTitle(isSelecting ? selectionTitle : "AGUI Apps")
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isSelecting {
                    selectionActionBar
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .overlay {
                if isLoadingDeepLink {
                    ZStack {
                        Color.black.opacity(0.25).ignoresSafeArea()
                        VStack(spacing: 12) {
                            ProgressView()
                                .controlSize(.large)
                            Text("Loading App…")
                                .font(.subheadline.weight(.medium))
                        }
                        .padding(24)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
                    }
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
                            #if os(iOS)
                            Button("Scan QR Code…", systemImage: "qrcode.viewfinder") {
                                isShowingQRScanner = true
                            }
                            #endif
                            Button("Import JSON File…", systemImage: "doc.badge.plus") {
                                isShowingFileImporter = true
                            }
                            if !AGUIBlockCache.shared.isEmpty {
                                Divider()
                                Button("Clear Block Cache", systemImage: "internaldrive", role: .destructive) {
                                    AGUIBlockCache.shared.clearAll()
                                }
                            }
                        } label: {
                            Label("Add App", systemImage: "plus")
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
                Text("Built-in samples are kept. Selected apps will be removed from this device.")
            }
            .alert(
                pendingDeepLink.map { "Load App from \"\($0.host)\"?" } ?? "Load App?",
                isPresented: Binding(
                    get: { pendingDeepLink != nil },
                    set: { if !$0 { pendingDeepLink = nil } }
                )
            ) {
                Button(pendingDeepLink?.mode == .install ? "Install" : "Load & Open") {
                    if let request = pendingDeepLink {
                        pendingDeepLink = nil
                        Task {
                            await handleDeepLink(request)
                        }
                    }
                }
                Button("Cancel", role: .cancel) {
                    pendingDeepLink = nil
                }
            } message: {
                Text(pendingDeepLink?.urlString ?? "")
            }
            .sheet(isPresented: $isShowingURLSheet) {
                ImportPayloadURLSheet { urlString in
                    let imported = try await library.importFromURL(urlString)
                    activePayload = imported
                }
            }
            .sheet(isPresented: $isShowingQRScanner) {
                QRScannerSheet(
                    onScanned: { request in
                        pendingDeepLink = request
                    },
                    onFallbackToURL: {
                        isShowingURLSheet = true
                    }
                )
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
                "Unable to Load App",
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
        .onOpenURL { url in
            if let request = AGUIDeepLinkRequest.parse(url) {
                pendingDeepLink = request
            } else {
                errorMessage = "Unsupported AGUI link: \(url.absoluteString)"
            }
        }
        #if os(iOS)
        .fullScreenCover(item: $activePayload) { payload in
            PayloadMiniAppView(payload: payload, library: library) {
                activePayload = nil
            }
        }
        #else
        .sheet(item: $activePayload) { payload in
            PayloadMiniAppView(payload: payload, library: library) {
                activePayload = nil
            }
            .frame(minWidth: 520, minHeight: 680)
        }
        #endif
    }

    @ViewBuilder
    private func payloadGrid(for items: [SavedPayload]) -> some View {
        LazyVGrid(columns: columns, spacing: 16) {
            ForEach(items) { payload in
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
                        if payload.isLiveURL {
                            Button("Reload from Server", systemImage: "arrow.clockwise") {
                                Task {
                                    do {
                                        _ = try await library.refresh(payload)
                                    } catch {
                                        errorMessage = error.localizedDescription
                                    }
                                }
                            }
                            if let urlString = payload.sourceURLString {
                                Button("Copy App URL", systemImage: "doc.on.doc") {
                                    copyToClipboard(urlString)
                                }
                            }
                        }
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
                            Button("Delete App", systemImage: "trash", role: .destructive) {
                                library.delete(payload)
                            }
                        }
                    }
                }
            }
        }
    }

    private var emptyAppsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: "sparkles.rectangle.stack")
                    .font(.title2)
                    .foregroundStyle(.tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Load an AGUI App")
                        .font(.headline)
                    Text("Paste a live service URL, scan a QR code, or open an agui:// link from a bot.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 10) {
                Button {
                    isShowingURLSheet = true
                } label: {
                    Label("Load URL", systemImage: "link")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)

                #if os(iOS)
                Button {
                    isShowingQRScanner = true
                } label: {
                    Label("Scan QR", systemImage: "qrcode.viewfinder")
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.bordered)
                #endif
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardSurfaceColor, in: RoundedRectangle(cornerRadius: 16))
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .strokeBorder(Color.gray.opacity(0.2), lineWidth: 1)
        )
    }

    private var cardSurfaceColor: Color {
        #if canImport(UIKit)
        Color(uiColor: .secondarySystemBackground)
        #elseif canImport(AppKit)
        Color(nsColor: .controlBackgroundColor)
        #else
        Color.gray.opacity(0.12)
        #endif
    }

    private var selectionTitle: String {
        selectedPayloadIDs.isEmpty ? "Select Apps" : "\(selectedPayloadIDs.count) Selected"
    }

    private var deleteButtonTitle: String {
        let count = selectedPayloadIDs.count
        return count <= 1 ? "Delete" : "Delete (\(count))"
    }

    private var deleteConfirmationTitle: String {
        let count = selectedPayloadIDs.count
        return count == 1 ? "Delete 1 Installed App?" : "Delete \(count) Installed Apps?"
    }

    private var selectionActionBar: some View {
        HStack(spacing: 12) {
            Text(selectedPayloadIDs.isEmpty ? "Tap installed apps to select" : "\(selectedPayloadIDs.count) selected")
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

    @MainActor
    private func handleDeepLink(_ request: AGUIDeepLinkRequest) async {
        isLoadingDeepLink = true
        defer { isLoadingDeepLink = false }
        do {
            let saved = try await library.importFromURL(request.urlString)
            if request.mode == .open {
                activePayload = saved
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func copyToClipboard(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}

private struct PayloadCardView: View {
    let payload: SavedPayload
    var isSelecting: Bool = false
    var isSelected: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: payload.document.icon ?? "rectangle.3.group.fill")
                    .font(.title2)
                    .foregroundStyle(.tint)
                    .frame(width: 40, height: 40)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))

                Spacer(minLength: 4)

                if isSelecting {
                    if payload.isBundled {
                        badgePill(
                            title: "Sample",
                            systemImage: "lock.fill",
                            foreground: .secondary,
                            background: Color.gray.opacity(0.14)
                        )
                    } else {
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .font(.title3)
                            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    }
                } else {
                    badgePill(
                        title: payload.source.badgeLabel,
                        systemImage: payload.source.systemImage,
                        foreground: payload.isLiveURL ? .green : .secondary,
                        background: payload.isLiveURL ? Color.green.opacity(0.14) : Color.gray.opacity(0.14)
                    )
                }
            }

            Text(payload.document.title)
                .font(.headline)
                .foregroundStyle(.primary)
                .lineLimit(2)

            if let host = payload.hostLabel, !host.isEmpty {
                Text(host)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            } else if let description = payload.document.description, !description.isEmpty {
                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }

            Spacer(minLength: 4)

            HStack {
                Text("v\(payload.document.schemaVersion)")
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

    private func badgePill(
        title: String,
        systemImage: String,
        foreground: Color,
        background: Color
    ) -> some View {
        HStack(spacing: 4) {
            Image(systemName: systemImage)
                .font(.caption2.weight(.semibold))
            Text(title)
                .font(.caption2.weight(.semibold))
                .lineLimit(1)
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(background, in: Capsule())
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(1)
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

/// Isolated mini-app host with stale-while-revalidate live URL updates, network/JS/cache diagnostics, and isolated state.
private struct PayloadMiniAppView: View {
    let payload: SavedPayload
    let library: PayloadLibraryStore
    let onClose: () -> Void

    @State private var currentPayload: SavedPayload
    @State private var reloadGeneration: Int = 0
    @State private var isShowingInspector = false
    @State private var session = MiniAppSession()

    init(payload: SavedPayload, library: PayloadLibraryStore, onClose: @escaping () -> Void) {
        self.payload = payload
        self.library = library
        self.onClose = onClose
        self._currentPayload = State(initialValue: payload)
    }

    private var sourceURL: URL? {
        if case .url(let raw) = currentPayload.source {
            return URL(string: raw)
        }
        return nil
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            AGUINavigationContainer(
                document: currentPayload.document,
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
            .id("\(currentPayload.id)#\(reloadGeneration)")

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
        .task(id: payload.id) {
            // Stale-while-revalidate: live URL apps mount at 0ms from cached snapshot while checking for updates quietly.
            guard currentPayload.isLiveURL else { return }
            await revalidateLiveApp(announceNotModified: false)
        }
        .sheet(isPresented: $isShowingInspector) {
            PayloadInspectorSheet(
                document: currentPayload.document,
                rawJSON: currentPayload.rawJSON,
                session: session,
                permissionManager: .shared,
                blockCache: .shared,
                onReloadFromServer: currentPayload.isLiveURL ? {
                    await revalidateLiveApp(announceNotModified: true)
                } : nil
            )
        }
    }

    @MainActor
    private func revalidateLiveApp(announceNotModified: Bool) async {
        do {
            let outcome = try await library.refresh(currentPayload)
            switch outcome {
            case .updated(let refreshed):
                currentPayload = refreshed
                reloadGeneration += 1
                session.toastMessage = "Updated from server"
            case .notModified(let refreshed):
                currentPayload = refreshed
                if announceNotModified {
                    session.toastMessage = "Already up to date (304)"
                }
            case .notLive:
                break
            }
        } catch {
            if announceNotModified {
                session.toastMessage = "Reload failed: \(error.localizedDescription)"
            }
        }
    }
}

#Preview {
    ContentView()
}
