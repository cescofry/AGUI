import SwiftUI
import AGUI

struct PayloadInspectorSheet: View {
    enum Tab: String, CaseIterable {
        case json = "JSON"
        case network = "Network"
        case jsLogs = "JS Logs"
        case permissions = "Perms"
    }

    let document: AGUIDocument
    let rawJSON: String
    let session: MiniAppSession
    let permissionManager: AGUIPermissionManager

    @Environment(\.dismiss) private var dismiss
    @State private var selectedTab: Tab = .json

    private func label(for tab: Tab) -> String {
        switch tab {
        case .json:
            return tab.rawValue
        case .network:
            return session.networkEntries.isEmpty ? tab.rawValue : "Net (\(session.networkEntries.count))"
        case .jsLogs:
            return session.jsEntries.isEmpty ? tab.rawValue : "JS (\(session.jsEntries.count))"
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
                            description: Text("Remote payload fetches triggered by this mini-app appear here.")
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

                case .permissions:
                    let _ = permissionManager.revision
                    if document.permissions.isEmpty {
                        ContentUnavailableView(
                            "No Permissions Declared",
                            systemImage: "hand.raised",
                            description: Text("This mini-app has not declared any system permissions.")
                        )
                    } else {
                        List {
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
            .navigationTitle("Payload Inspector")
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
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                }
            }
        }
    }
}
