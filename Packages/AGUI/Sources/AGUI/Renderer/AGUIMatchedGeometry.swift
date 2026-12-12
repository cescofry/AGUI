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

private struct AGUITopSafeAreaInsetKey: EnvironmentKey {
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

    var aguiTopSafeAreaInset: CGFloat {
        get { self[AGUITopSafeAreaInsetKey.self] }
        set { self[AGUITopSafeAreaInsetKey.self] = newValue }
    }
}

/// Applies a shared-element `matchedGeometryEffect` coordinated across base and overlay layers.
/// Preserves a single structural SwiftUI view branch on both layers so geometry interpolates smoothly
/// in both open and dismiss directions without view-identity destruction.
struct AGUIMatchedGeometryModifier: ViewModifier {
    let matchedGeometryId: String?

    @Environment(\.aguiMatchedNamespace) private var namespace
    @Environment(\.aguiClaimedMatchedIDs) private var claimedIDs
    @Environment(\.aguiIsTopOverlayLayer) private var isTopOverlayLayer

    @ViewBuilder
    func body(content: Content) -> some View {
        if let id = matchedGeometryId, !id.isEmpty, let namespace {
            let isHiddenUnderlying = !isTopOverlayLayer && claimedIDs.contains(id)
            content
                .matchedGeometryEffect(
                    id: id,
                    in: namespace,
                    properties: .frame,
                    anchor: .center,
                    isSource: !isHiddenUnderlying
                )
                .opacity(isHiddenUnderlying ? 0 : 1)
                .allowsHitTesting(!isHiddenUnderlying)
        } else {
            content
        }
    }
}
