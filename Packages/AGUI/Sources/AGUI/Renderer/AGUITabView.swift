import SwiftUI

/// Native SwiftUI `TabView` container rendering local screens, pre-cached screen blocks,
/// remote URL-hydrated screens (with instant minimal shells), or inline node trees per tab.
struct AGUITabView: View {
    let selectionBind: String?
    let tabs: [AGUITabItem]
    let document: AGUIDocument
    let store: AGUIStateStore
    let actionContext: AGUIActionExecutionContext
    let resourceBundle: Bundle

    @State private var localSelection: String

    init(
        selectionBind: String?,
        tabs: [AGUITabItem],
        document: AGUIDocument,
        store: AGUIStateStore,
        actionContext: AGUIActionExecutionContext,
        resourceBundle: Bundle
    ) {
        self.selectionBind = selectionBind
        self.tabs = tabs
        self.document = document
        self.store = store
        self.actionContext = actionContext
        self.resourceBundle = resourceBundle
        let initial = selectionBind.flatMap { store.value(forPath: $0, scope: actionContext.scope)?.stringValue }
            ?? tabs.first?.id
            ?? ""
        self._localSelection = State(initialValue: initial)
    }

    private var selectionBinding: Binding<String> {
        if let selectionBind, !selectionBind.isEmpty {
            return Binding(
                get: {
                    if let current = store.value(forPath: selectionBind, scope: actionContext.scope)?.stringValue,
                       !current.isEmpty {
                        return current
                    }
                    return tabs.first?.id ?? ""
                },
                set: { newValue in
                    AGUIKeyboard.dismiss()
                    store.set(selectionBind, to: .string(newValue))
                }
            )
        }
        return Binding(
            get: { localSelection },
            set: { newValue in
                AGUIKeyboard.dismiss()
                localSelection = newValue
            }
        )
    }

    var body: some View {
        TabView(selection: selectionBinding) {
            ForEach(tabs) { tab in
                let labelTitle = store.interpolate(tab.title, scope: actionContext.scope)
                let symbol = tab.systemImage.map { store.interpolate($0, scope: actionContext.scope) }
                let badgeText = resolvedBadge(for: tab)

                tabContent(for: tab)
                    .tabItem {
                        if let symbol, !symbol.isEmpty {
                            Label(labelTitle, systemImage: symbol)
                        } else {
                            Text(labelTitle)
                        }
                    }
                    .modifier(OptionalTabBadgeModifier(badge: badgeText))
                    .tag(tab.id)
            }
        }
    }

    @ViewBuilder
    private func tabContent(for tab: AGUITabItem) -> some View {
        if let inlineNode = tab.node {
            AGUINodeView(
                node: inlineNode,
                document: document,
                store: store,
                actionContext: actionContext,
                resourceBundle: resourceBundle
            )
        } else if let remoteURL = tab.url, !remoteURL.isEmpty {
            AGUIRemoteSlotView(
                rawURL: remoteURL,
                method: tab.method,
                headers: tab.headers,
                data: tab.data,
                shell: tab.shell,
                cacheBlockId: tab.cacheBlockId,
                document: document,
                store: store,
                actionContext: actionContext,
                resourceBundle: resourceBundle
            )
        } else if let screenId = tab.screenId, !screenId.isEmpty {
            AGUIScreenSlotView(
                screenId: screenId,
                screenIdBind: nil,
                data: tab.data,
                document: document,
                store: store,
                actionContext: actionContext,
                resourceBundle: resourceBundle
            )
        } else {
            EmptyView()
        }
    }

    private func resolvedBadge(for tab: AGUITabItem) -> String? {
        if let badgeBind = tab.badgeBind, !badgeBind.isEmpty,
           let value = store.value(forPath: badgeBind, scope: actionContext.scope) {
            switch value {
            case .null:
                return nil
            case .int(let n):
                return n > 0 ? String(n) : nil
            case .bool(let b):
                return b ? "•" : nil
            default:
                let str = value.displayString.trimmingCharacters(in: .whitespacesAndNewlines)
                return str.isEmpty ? nil : str
            }
        }
        if let badge = tab.badge {
            let resolved = store.interpolate(badge, scope: actionContext.scope)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return resolved.isEmpty ? nil : resolved
        }
        return nil
    }
}

private struct OptionalTabBadgeModifier: ViewModifier {
    let badge: String?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let badge, !badge.isEmpty {
            content.badge(badge)
        } else {
            content
        }
    }
}
