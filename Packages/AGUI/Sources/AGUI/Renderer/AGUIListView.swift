import SwiftUI

enum AGUIListRefreshLayout {
    static let restingTopMargin: CGFloat = 8
    static let refreshingTopMargin: CGFloat = 48

    static func topContentMargin(hasRefresh: Bool, isRefreshing: Bool) -> CGFloat {
        guard hasRefresh else { return 0 }
        return isRefreshing ? refreshingTopMargin : restingTopMargin
    }
}

private struct AGUIListRowItem: Identifiable {
    let id: String
    let index: Int
    let value: AGUIValue
}

struct AGUIListView: View {
    let itemsBind: String?
    let dataSource: AGUIDataSource?
    let itemIdKey: String?
    let itemTemplate: AGUINode
    let emptyState: AGUINode?
    let listStyle: AGUIListStyleToken?
    let rowSeparator: AGUIRowSeparatorVisibility?
    let rowInsets: AGUIPadding?
    let rowBackground: String?
    let onItemTap: [AGUIAction]?
    let leadingSwipeActions: [AGUISwipeAction]?
    let trailingSwipeActions: [AGUISwipeAction]?
    let onRefresh: [AGUIAction]?
    let document: AGUIDocument
    let store: AGUIStateStore
    let actionContext: AGUIActionExecutionContext
    let resourceBundle: Bundle

    @State private var controller: AGUIDataSourceController?

    init(
        itemsBind: String?,
        dataSource: AGUIDataSource?,
        itemIdKey: String?,
        itemTemplate: AGUINode,
        emptyState: AGUINode?,
        listStyle: AGUIListStyleToken?,
        rowSeparator: AGUIRowSeparatorVisibility?,
        rowInsets: AGUIPadding?,
        rowBackground: String?,
        onItemTap: [AGUIAction]?,
        leadingSwipeActions: [AGUISwipeAction]?,
        trailingSwipeActions: [AGUISwipeAction]?,
        onRefresh: [AGUIAction]? = nil,
        document: AGUIDocument,
        store: AGUIStateStore,
        actionContext: AGUIActionExecutionContext,
        resourceBundle: Bundle
    ) {
        self.itemsBind = itemsBind
        self.dataSource = dataSource
        self.itemIdKey = itemIdKey
        self.itemTemplate = itemTemplate
        self.emptyState = emptyState
        self.listStyle = listStyle
        self.rowSeparator = rowSeparator
        self.rowInsets = rowInsets
        self.rowBackground = rowBackground
        self.onItemTap = onItemTap
        self.leadingSwipeActions = leadingSwipeActions
        self.trailingSwipeActions = trailingSwipeActions
        self.onRefresh = onRefresh
        self.document = document
        self.store = store
        self.actionContext = actionContext
        self.resourceBundle = resourceBundle
        self._controller = State(initialValue: dataSource.map { AGUIDataSourceController(dataSource: $0) })
    }

    private var currentQuery: String {
        guard let queryBind = dataSource?.queryBind, !queryBind.isEmpty else {
            return ""
        }
        return store.value(forPath: queryBind, scope: actionContext.scope)?.displayString ?? ""
    }

    private var resolvedItems: [AGUIValue] {
        if let controller {
            return controller.filteredItems(from: store)
        }
        if let itemsBind, !itemsBind.isEmpty {
            return store.value(forPath: itemsBind, scope: actionContext.scope)?.arrayValue ?? []
        }
        return []
    }

    private var rowItems: [AGUIListRowItem] {
        let idKey = itemIdKey ?? dataSource?.idKey ?? "id"
        var seen: [String: Int] = [:]
        return resolvedItems.enumerated().map { index, value in
            let baseID = AGUIDataSourceController.resolvedID(for: value, idKey: idKey) ?? "row-\(index)"
            let count = seen[baseID, default: 0]
            seen[baseID] = count + 1
            let uniqueID = count == 0 ? baseID : "\(baseID)#\(count)"
            return AGUIListRowItem(id: uniqueID, index: index, value: value)
        }
    }

    var body: some View {
        let rows = rowItems

        Group {
            if rows.isEmpty, let emptyState {
                AGUINodeView(
                    node: emptyState,
                    document: document,
                    store: store,
                    actionContext: actionContext,
                    resourceBundle: resourceBundle
                )
            } else {
                List {
                    Section {
                        ForEach(rows) { row in
                            let rowContext = makeRowContext(for: row)
                            AGUINodeView(
                                node: itemTemplate,
                                document: document,
                                store: store,
                                actionContext: rowContext,
                                resourceBundle: resourceBundle
                            )
                            .modifier(OptionalRowTapModifier(
                                actions: onItemTap,
                                store: store,
                                actionContext: rowContext
                            ))
                            .modifier(AGUISwipeActionsModifier(
                                edge: .leading,
                                actions: leadingSwipeActions,
                                store: store,
                                actionContext: rowContext
                            ))
                            .modifier(AGUISwipeActionsModifier(
                                edge: .trailing,
                                actions: trailingSwipeActions,
                                store: store,
                                actionContext: rowContext
                            ))
                            .modifier(AGUIRowSeparatorModifier(visibility: rowSeparator))
                            .modifier(OptionalRowInsetsModifier(insets: rowInsets))
                            .modifier(OptionalRowBackgroundModifier(
                                token: rowBackground,
                                store: store,
                                scope: rowContext.scope
                            ))
                        }
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                .modifier(AGUIListStyleModifier(token: listStyle))
                .clipped()
                .modifier(OptionalRefreshableModifier(
                    actions: onRefresh,
                    store: store,
                    actionContext: actionContext,
                    applyListClearance: true
                ))
            }
        }
        .onAppear {
            controller?.syncQuery(store: store, context: actionContext)
        }
        .onChange(of: currentQuery) { _, _ in
            controller?.syncQuery(store: store, context: actionContext)
        }
        .onDisappear {
            controller?.cancel()
        }
    }

    private func makeRowContext(for row: AGUIListRowItem) -> AGUIActionExecutionContext {
        var copy = actionContext
        copy.scope = actionContext.scope.merging(.item(row.value, index: row.index))
        return copy
    }
}

private struct OptionalRowTapModifier: ViewModifier {
    let actions: [AGUIAction]?
    let store: AGUIStateStore
    let actionContext: AGUIActionExecutionContext

    @ViewBuilder
    func body(content: Content) -> some View {
        if let actions, !actions.isEmpty {
            content
                .contentShape(Rectangle())
                .onTapGesture {
                    AGUIKeyboard.dismiss()
                    store.execute(actions, context: actionContext)
                }
        } else {
            content
        }
    }
}

private struct AGUISwipeActionsModifier: ViewModifier {
    let edge: HorizontalEdge
    let actions: [AGUISwipeAction]?
    let store: AGUIStateStore
    let actionContext: AGUIActionExecutionContext

    @ViewBuilder
    func body(content: Content) -> some View {
        if let actions, !actions.isEmpty {
            let allowsFullSwipe = actions.first?.allowsFullSwipe ?? false
            content.swipeActions(edge: edge, allowsFullSwipe: allowsFullSwipe) {
                ForEach(Array(actions.enumerated()), id: \.offset) { _, swipe in
                    let labelText = store.interpolate(swipe.label, scope: actionContext.scope)
                    let tintColor = swipe.tint.flatMap {
                        AGUIColorParser.color(from: store.interpolate($0, scope: actionContext.scope))
                    }
                    Button(role: swipe.role?.swiftUIRole) {
                        store.execute(swipe.actions, context: actionContext)
                    } label: {
                        if let systemImage = swipe.systemImage, !systemImage.isEmpty {
                            Label(labelText, systemImage: store.interpolate(systemImage, scope: actionContext.scope))
                        } else {
                            Text(labelText)
                        }
                    }
                    .modifier(OptionalSwipeTintModifier(color: tintColor))
                }
            }
        } else {
            content
        }
    }
}

private struct OptionalSwipeTintModifier: ViewModifier {
    let color: Color?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let color {
            content.tint(color)
        } else {
            content
        }
    }
}

private struct AGUIRowSeparatorModifier: ViewModifier {
    let visibility: AGUIRowSeparatorVisibility?

    @ViewBuilder
    func body(content: Content) -> some View {
        switch visibility {
        case .visible:
            content.listRowSeparator(.visible)
        case .hidden:
            content.listRowSeparator(.hidden)
        case .automatic, .none:
            content
        }
    }
}

private struct OptionalRowInsetsModifier: ViewModifier {
    let insets: AGUIPadding?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let insets {
            content.listRowInsets(insets.edgeInsets)
        } else {
            content
        }
    }
}

private struct OptionalRowBackgroundModifier: ViewModifier {
    let token: String?
    let store: AGUIStateStore
    let scope: AGUIEvaluationScope

    @ViewBuilder
    func body(content: Content) -> some View {
        if let token, let color = AGUIColorParser.color(from: store.interpolate(token, scope: scope)) {
            content.listRowBackground(color)
        } else {
            content
        }
    }
}

private struct AGUIListStyleModifier: ViewModifier {
    let token: AGUIListStyleToken?

    @ViewBuilder
    func body(content: Content) -> some View {
        switch token {
        case .plain, .automatic, .none:
            content.listStyle(.plain)
        case .inset:
            content.listStyle(.inset)
        case .insetGrouped:
            #if os(iOS)
            content.listStyle(.insetGrouped)
            #else
            content.listStyle(.inset)
            #endif
        case .grouped:
            #if os(iOS)
            content.listStyle(.grouped)
            #else
            content.listStyle(.inset)
            #endif
        case .sidebar:
            content.listStyle(.sidebar)
        }
    }
}
