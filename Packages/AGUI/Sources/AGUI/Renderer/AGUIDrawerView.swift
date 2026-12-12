import SwiftUI

/// Pure snapping geometry helpers for `AGUIDrawerView`, unit-testable without SwiftUI layout.
public enum AGUIDrawerDetentResolver {
    public static let defaultDetents: [AGUIDrawerDetent] = [.small, .medium, .large]

    public static func sortedDetents(_ detents: [AGUIDrawerDetent]?) -> [AGUIDrawerDetent] {
        guard let detents, !detents.isEmpty else {
            return defaultDetents
        }
        return detents.sorted { $0.resolvedFraction < $1.resolvedFraction }
    }

    public static func nearestDetent(
        forFraction fraction: Double,
        in detents: [AGUIDrawerDetent]
    ) -> AGUIDrawerDetent {
        let sorted = sortedDetents(detents)
        return sorted.min { lhs, rhs in
            abs(lhs.resolvedFraction - fraction) < abs(rhs.resolvedFraction - fraction)
        } ?? .medium
    }

    public static func shouldDismiss(
        predictedFraction: Double,
        in detents: [AGUIDrawerDetent],
        dismissible: Bool
    ) -> Bool {
        guard dismissible else { return false }
        let minFraction = sortedDetents(detents).first?.resolvedFraction ?? 0.25
        return predictedFraction < max(minFraction - 0.14, 0.08)
    }
}

struct AGUIDrawerView: View {
    let detents: [AGUIDrawerDetent]?
    let detentBind: String?
    let isPresentedBind: String?
    let dismissible: Bool?
    let dragIndicator: Bool?
    let interactiveBackground: Bool?
    let cornerRadius: Double?
    let backgroundColor: String?
    let background: AGUINode?
    let footer: AGUINode?
    let children: [AGUINode]
    let document: AGUIDocument
    let store: AGUIStateStore
    let actionContext: AGUIActionExecutionContext
    let resourceBundle: Bundle

    @State private var localDetent: AGUIDrawerDetent
    @State private var dragTranslation: CGFloat = 0

    init(
        detents: [AGUIDrawerDetent]?,
        detentBind: String?,
        isPresentedBind: String?,
        dismissible: Bool?,
        dragIndicator: Bool?,
        interactiveBackground: Bool?,
        cornerRadius: Double?,
        backgroundColor: String?,
        background: AGUINode?,
        footer: AGUINode?,
        children: [AGUINode],
        document: AGUIDocument,
        store: AGUIStateStore,
        actionContext: AGUIActionExecutionContext,
        resourceBundle: Bundle
    ) {
        self.detents = detents
        self.detentBind = detentBind
        self.isPresentedBind = isPresentedBind
        self.dismissible = dismissible
        self.dragIndicator = dragIndicator
        self.interactiveBackground = interactiveBackground
        self.cornerRadius = cornerRadius
        self.backgroundColor = backgroundColor
        self.background = background
        self.footer = footer
        self.children = children
        self.document = document
        self.store = store
        self.actionContext = actionContext
        self.resourceBundle = resourceBundle

        let sorted = AGUIDrawerDetentResolver.sortedDetents(detents)
        let bound = detentBind.flatMap { AGUIDrawerDetent.fromStateValue(store.value(forPath: $0, scope: actionContext.scope)) }
        let initial = bound ?? (sorted.contains(.medium) ? .medium : (sorted.first ?? .medium))
        self._localDetent = State(initialValue: initial)
    }

    private var sortedDetents: [AGUIDrawerDetent] {
        AGUIDrawerDetentResolver.sortedDetents(detents)
    }

    private var isPresented: Bool {
        guard let isPresentedBind, !isPresentedBind.isEmpty else {
            return true
        }
        return store.evaluateCondition(isPresentedBind, scope: actionContext.scope)
    }

    private var boundDetent: AGUIDrawerDetent? {
        guard let detentBind, !detentBind.isEmpty else { return nil }
        return AGUIDrawerDetent.fromStateValue(store.value(forPath: detentBind, scope: actionContext.scope))
    }

    private var activeDetent: AGUIDrawerDetent {
        boundDetent ?? localDetent
    }

    private var surfaceColor: Color {
        if let token = backgroundColor,
           let parsed = AGUIColorParser.color(from: store.interpolate(token, scope: actionContext.scope)) {
            return parsed
        }
        #if canImport(UIKit)
        return Color(uiColor: .systemBackground)
        #elseif canImport(AppKit)
        return Color(nsColor: .windowBackgroundColor)
        #else
        return Color.white
        #endif
    }

    var body: some View {
        GeometryReader { proxy in
            let totalHeight = max(proxy.size.height, 260)
            let sorted = sortedDetents
            let minFraction = sorted.first?.resolvedFraction ?? 0.25
            let maxFraction = sorted.last?.resolvedFraction ?? 0.88

            let baseHeight = CGFloat(activeDetent.resolvedFraction) * totalHeight
            let rawHeight = baseHeight - dragTranslation
            let minHeight = CGFloat(dismissible == true ? 0.05 : max(minFraction - 0.06, 0.12)) * totalHeight
            let maxHeight = CGFloat(min(maxFraction + 0.05, 0.96)) * totalHeight
            let clampedHeight = min(max(rawHeight, minHeight), maxHeight)

            ZStack(alignment: .bottom) {
                if let background {
                    AGUINodeView(
                        node: background,
                        document: document,
                        store: store,
                        actionContext: actionContext,
                        resourceBundle: resourceBundle
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .environment(\.aguiDrawerBottomInset, isPresented ? clampedHeight : 0)
                }

                if isPresented {
                    if interactiveBackground == false {
                        Color.black.opacity(0.28)
                            .ignoresSafeArea()
                            .onTapGesture {
                                dismissIfAllowed()
                            }
                    }

                    drawerCard(
                        height: clampedHeight,
                        totalHeight: totalHeight,
                        sorted: sorted
                    )
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .animation(.spring(duration: 0.34, bounce: 0.12), value: isPresented)
            .animation(.spring(duration: 0.34, bounce: 0.12), value: activeDetent)
        }
        .onChange(of: boundDetent) { _, next in
            if let next {
                localDetent = next
            }
        }
    }

    private func drawerCard(
        height: CGFloat,
        totalHeight: CGFloat,
        sorted: [AGUIDrawerDetent]
    ) -> some View {
        let radius = CGFloat(cornerRadius ?? 20)
        let shape = UnevenRoundedRectangle(
            topLeadingRadius: radius,
            bottomLeadingRadius: 0,
            bottomTrailingRadius: 0,
            topTrailingRadius: radius
        )

        return VStack(spacing: 0) {
            // Dedicated drag handle strip for crisp gesture ergonomics alongside internal scrolling
            VStack(spacing: 0) {
                if dragIndicator != false {
                    Capsule()
                        .fill(Color.secondary.opacity(0.38))
                        .frame(width: 38, height: 5)
                        .padding(.top, 10)
                        .padding(.bottom, 8)
                } else {
                    Spacer().frame(height: 12)
                }
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { value in
                        dragTranslation = value.translation.height
                    }
                    .onEnded { value in
                        let predictedHeight = CGFloat(activeDetent.resolvedFraction) * totalHeight - value.predictedEndTranslation.height
                        let predictedFraction = Double(predictedHeight / totalHeight)

                        if AGUIDrawerDetentResolver.shouldDismiss(
                            predictedFraction: predictedFraction,
                            in: sorted,
                            dismissible: dismissible == true
                        ) {
                            withAnimation(.spring(duration: 0.32, bounce: 0.1)) {
                                dragTranslation = 0
                            }
                            dismissIfAllowed()
                            return
                        }

                        let snapped = AGUIDrawerDetentResolver.nearestDetent(
                            forFraction: predictedFraction,
                            in: sorted
                        )
                        withAnimation(.spring(duration: 0.34, bounce: 0.12)) {
                            dragTranslation = 0
                            localDetent = snapped
                            if let detentBind, !detentBind.isEmpty {
                                store.set(detentBind, to: snapped.stateValue)
                            }
                        }
                    }
            )

            // Main drawer content
            VStack(spacing: 0) {
                ForEach(Array(children.enumerated()), id: \.offset) { _, child in
                    AGUINodeView(
                        node: child,
                        document: document,
                        store: store,
                        actionContext: actionContext,
                        resourceBundle: resourceBundle
                    )
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            // Optional pinned footer (button dock)
            if let footer {
                Divider()
                AGUINodeView(
                    node: footer,
                    document: document,
                    store: store,
                    actionContext: actionContext,
                    resourceBundle: resourceBundle
                )
                .frame(maxWidth: .infinity)
                .background(surfaceColor)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height, alignment: .top)
        .background(
            surfaceColor
                .clipShape(shape)
                .shadow(color: Color.black.opacity(0.16), radius: 14, x: 0, y: -4)
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private func dismissIfAllowed() {
        guard dismissible == true, let isPresentedBind, !isPresentedBind.isEmpty else { return }
        withAnimation(.spring(duration: 0.32, bounce: 0.1)) {
            store.set(isPresentedBind, to: .bool(false))
        }
    }
}
