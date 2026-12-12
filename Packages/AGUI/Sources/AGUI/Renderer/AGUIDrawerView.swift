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

    /// Resolves the target snap detent after a drag gesture using stationary-space translation and velocity,
    /// so brisk flicks reliably step to the next detent while tiny jiggles stay on the current detent.
    public static func resolveTargetDetent(
        current: AGUIDrawerDetent,
        actualFraction: Double,
        predictedFraction: Double,
        in detents: [AGUIDrawerDetent]
    ) -> AGUIDrawerDetent {
        let sorted = sortedDetents(detents)
        guard !sorted.isEmpty else { return current }

        let currentIndex = sorted.firstIndex(of: current)
            ?? sorted.enumerated().min {
                abs($0.element.resolvedFraction - current.resolvedFraction) < abs($1.element.resolvedFraction - current.resolvedFraction)
            }?.offset
            ?? 0

        let currentFraction = sorted[currentIndex].resolvedFraction
        let actualDelta = actualFraction - currentFraction
        let velocityDelta = predictedFraction - actualFraction
        let totalPredictedDelta = predictedFraction - currentFraction

        // Upward drag/flick (expanding the drawer)
        if totalPredictedDelta > 0.045 || actualDelta > 0.06 || velocityDelta > 0.055 {
            let predictedNearest = nearestDetent(forFraction: predictedFraction, in: sorted)
            if predictedNearest.resolvedFraction > currentFraction + 0.001 {
                return predictedNearest
            }
            let nextIndex = min(currentIndex + 1, sorted.count - 1)
            return sorted[nextIndex]
        }

        // Downward drag/flick (collapsing the drawer)
        if totalPredictedDelta < -0.045 || actualDelta < -0.06 || velocityDelta < -0.055 {
            let predictedNearest = nearestDetent(forFraction: predictedFraction, in: sorted)
            if predictedNearest.resolvedFraction < currentFraction - 0.001 {
                return predictedNearest
            }
            let prevIndex = max(currentIndex - 1, 0)
            return sorted[prevIndex]
        }

        // Small wiggle with low velocity: snap by actual position
        return nearestDetent(forFraction: actualFraction, in: sorted)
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
    private static let containerSpaceName = "agui.drawer.containerSpace"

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
    @State private var isDragging: Bool = false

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

            let snappedHeight = CGFloat(activeDetent.resolvedFraction) * totalHeight
            let rawHeight = snappedHeight - dragTranslation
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
                    // Pass snapped detent height (not per-frame drag height) so MapKit stays jitter-free during drags.
                    .environment(\.aguiDrawerBottomInset, isPresented ? snappedHeight : 0)
                    .environment(\.aguiTopSafeAreaInset, proxy.safeAreaInsets.top)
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
            .coordinateSpace(name: Self.containerSpaceName)
            .animation(.spring(duration: 0.34, bounce: 0.12), value: isPresented)
            .animation(isDragging ? nil : .spring(duration: 0.34, bounce: 0.12), value: activeDetent)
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

        let handleDragGesture = DragGesture(
            minimumDistance: 3,
            coordinateSpace: .named(Self.containerSpaceName)
        )
        .onChanged { value in
            isDragging = true
            dragTranslation = value.translation.height
        }
        .onEnded { value in
            finishDrag(value: value, totalHeight: totalHeight, sorted: sorted)
        }

        // Secondary drag gesture on the drawer body: yields automatically to inner List / ScrollView scrolling,
        // while catching drags started on non-scrollable headers, titles, cards, padding, or sticky footers.
        let bodyDragGesture = DragGesture(
            minimumDistance: 10,
            coordinateSpace: .named(Self.containerSpaceName)
        )
        .onChanged { value in
            isDragging = true
            dragTranslation = value.translation.height
        }
        .onEnded { value in
            finishDrag(value: value, totalHeight: totalHeight, sorted: sorted)
        }

        let topCushion: CGFloat = 18
        let handleStripHeight: CGFloat = 40

        return VStack(spacing: 0) {
            // Transparent 18pt touch cushion above the visible rounded top edge + 40pt handle strip = 58pt dedicated grab zone.
            VStack(spacing: 0) {
                Color.clear
                    .frame(height: topCushion)

                ZStack {
                    surfaceColor
                        .clipShape(shape)
                        .shadow(color: Color.black.opacity(0.14), radius: 12, x: 0, y: -4)

                    if dragIndicator != false {
                        Capsule()
                            .fill(Color.primary.opacity(0.32))
                            .frame(width: 52, height: 5.5)
                            .padding(.top, 12)
                            .padding(.bottom, 16)
                    } else {
                        Spacer().frame(height: 32)
                    }
                }
                .frame(height: handleStripHeight)
            }
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
            .highPriorityGesture(handleDragGesture)

            // Main drawer content + pinned footer
            VStack(spacing: 0) {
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
            .frame(height: max(height - handleStripHeight, 0), alignment: .top)
            .background(
                surfaceColor
                    .ignoresSafeArea(edges: .bottom)
            )
            .contentShape(Rectangle())
            .gesture(bodyDragGesture)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height + topCushion, alignment: .top)
        .transaction { tx in
            if isDragging {
                tx.animation = nil
            }
        }
    }

    private func finishDrag(
        value: DragGesture.Value,
        totalHeight: CGFloat,
        sorted: [AGUIDrawerDetent]
    ) {
        let currentBase = CGFloat(activeDetent.resolvedFraction) * totalHeight
        let actualFraction = Double((currentBase - value.translation.height) / totalHeight)
        let predictedFraction = Double((currentBase - value.predictedEndTranslation.height) / totalHeight)

        if AGUIDrawerDetentResolver.shouldDismiss(
            predictedFraction: predictedFraction,
            in: sorted,
            dismissible: dismissible == true
        ) {
            isDragging = false
            withAnimation(.spring(duration: 0.32, bounce: 0.1)) {
                dragTranslation = 0
            }
            dismissIfAllowed()
            return
        }

        let snapped = AGUIDrawerDetentResolver.resolveTargetDetent(
            current: activeDetent,
            actualFraction: actualFraction,
            predictedFraction: predictedFraction,
            in: sorted
        )
        isDragging = false
        withAnimation(.spring(duration: 0.34, bounce: 0.12)) {
            dragTranslation = 0
            localDetent = snapped
            if let detentBind, !detentBind.isEmpty {
                store.set(detentBind, to: snapped.stateValue)
            }
        }
    }

    private func dismissIfAllowed() {
        guard dismissible == true, let isPresentedBind, !isPresentedBind.isEmpty else { return }
        withAnimation(.spring(duration: 0.32, bounce: 0.1)) {
            store.set(isPresentedBind, to: .bool(false))
        }
    }
}
