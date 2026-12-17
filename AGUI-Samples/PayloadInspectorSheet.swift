import SwiftUI
import AGUI

struct PayloadInspectorSheet: View {
    enum Tab: String, CaseIterable {
        case json = "JSON"
        case network = "Net"
        case jsLogs = "JS"
        case cache = "Cache"
        case permissions = "Perms"
    }

    let document: AGUIDocument
    let rawJSON: String
    let session: MiniAppSession
    let permissionManager: AGUIPermissionManager
    var blockCache: AGUIBlockCache = .shared
    var onReloadFromServer: (() async -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab: Tab = .json
    @State private var cacheRevision: Int = 0
    @State private var isReloading: Bool = false

    private func label(for tab: Tab) -> String {
        switch tab {
        case .json:
            return tab.rawValue
        case .network:
            return session.networkEntries.isEmpty ? tab.rawValue : "Net (\(session.networkEntries.count))"
        case .jsLogs:
            return session.jsEntries.isEmpty ? tab.rawValue : "JS (\(session.jsEntries.count))"
        case .cache:
            let _ = cacheRevision
            let count = blockCache.stats().entryCount
            return count == 0 ? tab.rawValue : "Cache (\(count))"
        case .permissions:
            return document.permissions.isEmpty ? tab.rawValue : "Perms (\(document.permissions.count))"
        }
    }

    private func color(for level: AGUIJavaScriptLogEntry.Level) -> Color {
        switch level {
        case .log: return .blue
        case .warn: return .orange
        case .error: return .red
        }
    }

    private func formattedBytes(_ bytes: Int) -> String {
        if bytes < 1024 {
            return "\(bytes) B"
        }
        return String(format: "%.1f KB", Double(bytes) / 1024.0)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("Inspector", selection: $selectedTab) {
                    ForEach(Tab.allCases, id: \.self) { tab in
                        Text(label(for: tab)).tag(tab)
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
                    if session.networkEntries.isEmpty {
                        ContentUnavailableView(
                            "No Network Requests Yet",
                            systemImage: "network",
                            description: Text("Remote payload fetches, block downloads, and callbacks appear here.")
                        )
                    } else {
                        List(session.networkEntries) { entry in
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
                                            .foregroundStyle(((200...299).contains(code) || code == 304) ? .green : .red)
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

                case .jsLogs:
                    if session.jsEntries.isEmpty {
                        ContentUnavailableView(
                            "No JavaScript Logs Yet",
                            systemImage: "terminal",
                            description: Text("console.log/warn/error messages and caught JS exceptions appear here.")
                        )
                    } else {
                        List(session.jsEntries) { entry in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(entry.level.rawValue.uppercased())
                                        .font(.caption2.monospaced().weight(.bold))
                                        .foregroundStyle(color(for: entry.level))
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .background(color(for: entry.level).opacity(0.14), in: RoundedRectangle(cornerRadius: 4))
                                    Text(entry.bindingId)
                                        .font(.caption.monospaced().weight(.semibold))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(entry.timestamp, style: .time)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.tertiary)
                                }
                                Text(entry.message)
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                            }
                            .padding(.vertical, 2)
                        }
                    }

                case .cache:
                    let _ = cacheRevision
                    let stats = blockCache.stats()
                    let entries = blockCache.allEntries()

                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            cacheMetric(title: "Blocks", value: "\(stats.entryCount)")
                            cacheMetric(title: "Size", value: formattedBytes(stats.totalBytes))
                            cacheMetric(title: "Hits", value: "\(stats.hits)")
                            cacheMetric(title: "304s", value: "\(stats.revalidated304Count)")
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 10)

                        if entries.isEmpty {
                            ContentUnavailableView(
                                "Block Cache Empty",
                                systemImage: "internaldrive",
                                description: Text("Imported and prefetched external blocks (`styles`, `node`, `screen`, `actions`) are cached here for 0ms reuse.")
                            )
                        } else {
                            List(entries) { entry in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        Text(entry.id)
                                            .font(.subheadline.weight(.semibold))
                                        Text(entry.kind.rawValue)
                                            .font(.caption2.monospaced().weight(.bold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.accentColor.opacity(0.14), in: Capsule())
                                        Spacer()
                                        Text(formattedBytes(entry.byteCount))
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                    }
                                    Text(entry.url)
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(2)
                                    HStack(spacing: 10) {
                                        if let version = entry.version {
                                            Text("ver: \(version)")
                                                .font(.caption2.monospaced())
                                                .foregroundStyle(.tertiary)
                                                .lineLimit(1)
                                        }
                                        if let etag = entry.etag {
                                            Text("etag: \(etag)")
                                                .font(.caption2.monospaced())
                                                .foregroundStyle(.tertiary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        Text(entry.lastAccessedAt, style: .time)
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                    }

                case .permissions:
                    let _ = permissionManager.revision
                    if document.permissions.isEmpty && document.networkDomains.isEmpty {
                        ContentUnavailableView(
                            "No Permissions Declared",
                            systemImage: "hand.raised",
                            description: Text("This mini-app has not declared any system permissions or network domain allowlists.")
                        )
                    } else {
                        List {
                            if !document.networkDomains.isEmpty {
                                Section("Allowed Network Domains") {
                                    ForEach(document.networkDomains, id: \.self) { domain in
                                        Label(domain, systemImage: "lock.shield")
                                            .font(.caption.monospaced())
                                    }
                                }
                            }
                            if !document.permissions.isEmpty {
                                Section("System Permissions") {
                                    ForEach(document.permissions, id: \.type) { declaration in
                                        let miniGrant = permissionManager.miniAppGrant(
                                            for: declaration.type,
                                            appId: document.id
                                        )
                                        let effective = permissionManager.effectiveStatus(
                                            for: declaration.type,
                                            appId: document.id,
                                            declaredPermissions: document.permissions
                                        )
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack {
                                                Label(declaration.type.displayTitle, systemImage: declaration.type.systemImage)
                                                    .font(.subheadline.weight(.semibold))
                                                Spacer()
                                                Text(effective.rawValue)
                                                    .font(.caption.monospaced().weight(.semibold))
                                                    .foregroundStyle(effective == .authorized ? .green : .secondary)
                                            }
                                            Text(declaration.purpose)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            HStack {
                                                Text("Mini-app grant: \(miniGrant.rawValue)")
                                                    .font(.caption2.monospaced())
                                                    .foregroundStyle(.tertiary)
                                                Spacer()
                                                if miniGrant != .notDetermined {
                                                    Button("Revoke", role: .destructive) {
                                                        permissionManager.revokePermission(
                                                            declaration.type,
                                                            appId: document.id
                                                        )
                                                    }
                                                    .font(.caption.weight(.semibold))
                                                    .buttonStyle(.bordered)
                                                }
                                            }
                                        }
                                        .padding(.vertical, 4)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("App Inspector")
            .toolbar {
                if selectedTab == .network && !session.networkEntries.isEmpty {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Clear") {
                            session.clearNetwork()
                        }
                    }
                } else if selectedTab == .jsLogs && !session.jsEntries.isEmpty {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Clear") {
                            session.clearJS()
                        }
                    }
                } else if selectedTab == .cache && blockCache.stats().entryCount > 0 {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Clear Cache", role: .destructive) {
                            blockCache.clearAll()
                            cacheRevision += 1
                        }
                    }
                } else if let onReloadFromServer {
                    ToolbarItem(placement: .cancellationAction) {
                        if isReloading {
                            ProgressView()
                        } else {
                            Button("Reload", systemImage: "arrow.clockwise") {
                                isReloading = true
                                Task {
                                    await onReloadFromServer()
                                    isReloading = false
                                }
                            }
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }

    private func cacheMetric(title: String, value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.subheadline.monospaced().weight(.bold))
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.gray.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }
}
