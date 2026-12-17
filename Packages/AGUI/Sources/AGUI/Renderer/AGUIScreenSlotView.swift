import SwiftUI

/// Embeds a secondary screen from `document.screens` inline inside a parent container (such as a `drawer`)
/// with its own isolated `AGUIStateStore`, `lifecycle`, and `bindings` while sharing `$app`, navigation,
/// network, and permissions with the host mini-app.
struct AGUIScreenSlotView: View {
    let screenId: String?
    let screenIdBind: String?
    let data: AGUINavigationData?
    let document: AGUIDocument
    let store: AGUIStateStore
    let actionContext: AGUIActionExecutionContext
    let resourceBundle: Bundle

    private var resolvedScreenId: String? {
        if let screenIdBind, !screenIdBind.isEmpty,
           let bound = store.value(forPath: screenIdBind, scope: actionContext.scope)?.stringValue,
           !bound.isEmpty {
            return bound
        }
        return screenId
    }

    private func resolveScreenDocument(for activeID: String) -> AGUIDocument? {
        if let local = document.makeScreenDocument(screenId: activeID) {
            return local
        }
        let cache = actionContext.blockResolver?.cache ?? .shared
        if let cached = cache.cachedScreen(id: activeID) {
            return document.makeScreenDocument(screen: cached, screenId: activeID)
        }
        return nil
    }

    var body: some View {
        if let activeID = resolvedScreenId,
           let screenDoc = resolveScreenDocument(for: activeID) {
            let input = data?.resolve(from: store, scope: actionContext.scope) ?? [:]
            AGUIRootView(
                document: screenDoc,
                navigationTitle: nil,
                sourceURL: actionContext.sourceURL,
                activationInput: input,
                appState: store.appState,
                navigationController: actionContext.navigation,
                networkController: actionContext.networkController ?? AGUINetworkController.shared,
                permissionManager: actionContext.permissionManager ?? .shared,
                blockResolver: actionContext.blockResolver ?? AGUIBlockResolver(),
                actionRegistry: actionContext.registry,
                onJavaScriptLog: store.onJavaScriptLog,
                resourceBundle: resourceBundle
            )
            .id(activeID)
        } else {
            EmptyView()
        }
    }
}
