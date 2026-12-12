import SwiftUI

private struct AGUIMatchedNamespaceKey: EnvironmentKey {
    static let defaultValue: Namespace.ID? = nil
}

private struct AGUIClaimedMatchedIDsKey: EnvironmentKey {
    static let defaultValue: Set<String> = []
}

private struct AGUIIsTopOverlayLayerKey: EnvironmentKey {
    static let defaultValue: Bool = false
}

private struct AGUIDrawerBottomInsetKey: EnvironmentKey {
    static let defaultValue: CGFloat = 0
}

extension EnvironmentValues {
    var aguiMatchedNamespace: Namespace.ID? {
        get { self[AGUIMatchedNamespaceKey.self] }
        set { self[AGUIMatchedNamespaceKey.self] = newValue }
    }

    var aguiClaimedMatchedIDs: Set<String> {
        get { self[AGUIClaimedMatchedIDsKey.self] }
        set { self[AGUIClaimedMatchedIDsKey.self] = newValue }
    }

    var aguiIsTopOverlayLayer: Bool {
        get { self[AGUIIsTopOverlayLayerKey.self] }
        set { self[AGUIIsTopOverlayLayerKey.self] = newValue }
    }

    var aguiDrawerBottomInset: CGFloat {
        get { self[AGUIDrawerBottomInsetKey.self] }
        set { self[AGUIDrawerBottomInsetKey.self] = newValue }
    }
}

/// Applies a shared-element `matchedGeometryEffect` coordinated across base and overlay layers.
/// When an active overlay screen claims the same `matchedGeometryId`, the underlying screen's
/// matching view preserves its layout slot via `.hidden()` without claiming geometry ownership,
/// enabling a clean, glitch-free hero morph in both directions.
struct AGUIMatchedGeometryModifier: ViewModifier {
    let matchedGeometryId: String?

    @Environment(\.aguiMatchedNamespace) private var namespace
    @Environment(\.aguiClaimedMatchedIDs) private var claimedIDs
    @Environment(\.aguiIsTopOverlayLayer) private var isTopOverlayLayer

    @ViewBuilder
    func body(content: Content) -> some View {
        if let id = matchedGeometryId, !id.isEmpty, let namespace {
            if !isTopOverlayLayer && claimedIDs.contains(id) {
                content.hidden()
            } else {
                content.matchedGeometryEffect(id: id, in: namespace)
            }
        } else {
            content
        }
    }
}
