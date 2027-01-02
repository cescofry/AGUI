import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

// TODO: Add lightweight SwiftUI UI/snapshot tests (e.g. UIHostingController or XCUITest)
// covering interactive containers (`list`, `drawer`, `screenSlot`, `overlay`) and future containers (`tabs`).
struct AGUINodeView: View {
    let node: AGUINode
    let document: AGUIDocument
    let store: AGUIStateStore
    let actionContext: AGUIActionExecutionContext
    let resourceBundle: Bundle
    var visitedBlockRefs: Set<String> = []

    var body: some View {
        let scope = actionContext.scope
        let isVisible = node.visibleWhen.map { store.evaluateCondition($0, scope: scope) } ?? true

        Group {
            if isVisible {
                let resolvedStyle = document.resolvedStyle(for: node, store: store, scope: scope)
                let isDisabled = node.disabledWhen.map { store.evaluateCondition($0, scope: scope) } ?? false
                let stylesButtonLabelInternally = isCustomPlainButton(resolvedStyle: resolvedStyle)
                renderKind(resolvedStyle: resolvedStyle, stylesButtonLabelInternally: stylesButtonLabelInternally)
                    .modifier(OptionalStyleModifier(style: resolvedStyle, enabled: !stylesButtonLabelInternally))
                    .modifier(OptionalTapActionModifier(
                        actions: node.onTap,
                        isDisabled: isDisabled,
                        store: store,
                        actionContext: actionContext
                    ))
                    .modifier(OptionalLongPressTooltipModifier(
                        tooltip: node.longPressTooltip,
                        isDisabled: isDisabled,
                        store: store,
                        actionContext: actionContext
                    ))
                    .modifier(OptionalContextMenuModifier(
                        items: node.contextMenu,
                        isDisabled: isDisabled,
                        store: store,
                        actionContext: actionContext
                    ))
                    .modifier(AGUIMatchedGeometryModifier(matchedGeometryId: node.matchedGeometryId))
                    .modifier(OptionalTransitionModifier(transition: node.transition))
                    .modifier(OptionalStyleAnimationModifier(animation: node.animation, value: resolvedStyle))
                    .disabled(isDisabled)
            }
        }
        .modifier(OptionalVisibilityAnimationModifier(animation: node.animation, isVisible: isVisible))
    }

    private func isCustomPlainButton(resolvedStyle: AGUIStyle) -> Bool {
        if case .button = node.kind, resolvedStyle.buttonStyle == .plain {
            return true
        }
        return false
    }

    @ViewBuilder
    private func renderKind(resolvedStyle: AGUIStyle, stylesButtonLabelInternally: Bool) -> some View {
        switch node.kind {
        case .vstack(let spacing, let alignment, let children):
            VStack(
                alignment: alignment?.horizontalAlignment ?? .center,
                spacing: spacing.map { CGFloat($0) }
            ) {
                renderChildren(children)
            }

        case .hstack(let spacing, let alignment, let children):
            HStack(
                alignment: alignment?.verticalAlignment ?? .center,
                spacing: spacing.map { CGFloat($0) }
            ) {
                renderChildren(children)
            }

        case .zstack(let alignment, let children):
            ZStack(alignment: alignment?.swiftUIAlignment ?? .center) {
                renderChildren(children)
            }

        case .scroll(let axis, let showsIndicators, let children):
            ScrollView(
                axis?.swiftUIAxis ?? .vertical,
                showsIndicators: showsIndicators ?? true
            ) {
                if axis == .horizontal {
                    HStack {
                        renderChildren(children)
                    }
                } else {
                    VStack {
                        renderChildren(children)
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .modifier(OptionalRefreshableModifier(
                actions: node.onRefresh,
                store: store,
                actionContext: actionContext
            ))

        case .spacer(let minLength):
            Spacer(minLength: minLength.map { CGFloat($0) })

        case .list(
            let itemsBind,
            let dataSource,
            let itemIdKey,
            let itemTemplate,
            let emptyState,
            let listStyle,
            let rowSeparator,
            let rowInsets,
            let rowBackground,
            let onItemTap,
            let leadingSwipeActions,
            let trailingSwipeActions
        ):
            AGUIListView(
                itemsBind: itemsBind,
                dataSource: dataSource,
                itemIdKey: itemIdKey,
                itemTemplate: itemTemplate,
                emptyState: emptyState,
                listStyle: listStyle,
                rowSeparator: rowSeparator,
                rowInsets: rowInsets,
                rowBackground: rowBackground,
                onItemTap: onItemTap,
                leadingSwipeActions: leadingSwipeActions,
                trailingSwipeActions: trailingSwipeActions,
                onRefresh: node.onRefresh,
                document: document,
                store: store,
                actionContext: actionContext,
                resourceBundle: resourceBundle
            )

        case .drawer(
            let detents,
            let detentBind,
            let isPresentedBind,
            let dismissible,
            let dragIndicator,
            let interactiveBackground,
            let cornerRadius,
            let backgroundColor,
            let background,
            let footer,
            let children
        ):
            AGUIDrawerView(
                detents: detents,
                detentBind: detentBind,
                isPresentedBind: isPresentedBind,
                dismissible: dismissible,
                dragIndicator: dragIndicator,
                interactiveBackground: interactiveBackground,
                cornerRadius: cornerRadius,
                backgroundColor: backgroundColor,
                background: background,
                footer: footer,
                children: children,
                document: document,
                store: store,
                actionContext: actionContext,
                resourceBundle: resourceBundle
            )

        case .screenSlot(let screenId, let screenIdBind, let data):
            AGUIScreenSlotView(
                slotId: node.id,
                screenId: screenId,
                screenIdBind: screenIdBind,
                data: data,
                document: document,
                store: store,
                actionContext: actionContext,
                resourceBundle: resourceBundle
            )

        case .remoteSlot(let url, let method, let headers, let data, let shell, let cacheBlockId):
            AGUIRemoteSlotView(
                rawURL: url,
                method: method,
                headers: headers,
                data: data,
                shell: shell,
                cacheBlockId: cacheBlockId,
                document: document,
                store: store,
                actionContext: actionContext,
                resourceBundle: resourceBundle
            )

        case .tabs(let selectionBind, let tabs):
            AGUITabView(
                selectionBind: selectionBind,
                tabs: tabs,
                document: document,
                store: store,
                actionContext: actionContext,
                resourceBundle: resourceBundle
            )

        case .text(let template, let lineLimit, let multilineAlignment):
            Text(store.interpolate(template, scope: actionContext.scope))
                .lineLimit(lineLimit)
                .multilineTextAlignment(multilineAlignment?.textAlignment ?? .leading)

        case .image(let artifactId, let systemName, let url, let contentMode, let renderingMode):
            AGUIArtifactImageView(
                artifactId: artifactId,
                systemName: systemName,
                url: url,
                contentMode: contentMode,
                renderingMode: renderingMode,
                style: resolvedStyle,
                artifacts: document.artifacts,
                store: store,
                scope: actionContext.scope,
                resourceBundle: resourceBundle
            )

        case .button(let label, let systemImage, let actions, let role):
            let resolvedLabel = store.interpolate(label, scope: actionContext.scope)
            Button(role: role?.swiftUIRole) {
                AGUIKeyboard.dismiss()
                store.execute(actions, context: actionContext)
            } label: {
                if stylesButtonLabelInternally {
                    Group {
                        if let systemImage {
                            Label(resolvedLabel, systemImage: store.interpolate(systemImage, scope: actionContext.scope))
                        } else {
                            Text(resolvedLabel)
                        }
                    }
                    .aguiStyle(resolvedStyle)
                    .contentShape(Rectangle())
                } else {
                    Group {
                        if let systemImage {
                            Label(resolvedLabel, systemImage: store.interpolate(systemImage, scope: actionContext.scope))
                        } else {
                            Text(resolvedLabel)
                        }
                    }
                    .frame(
                        maxWidth: resolvedStyle.maxWidth?.cgFloatValue,
                        alignment: resolvedStyle.frameAlignment?.swiftUIAlignment ?? .center
                    )
                }
            }
            .aguiButtonStyle(resolvedStyle.buttonStyle)

        case .divider:
            Divider()

        case .toggle(let label, let bind, let systemImage, let toggleStyle):
            AGUIToggleView(
                label: label,
                bind: bind,
                systemImage: systemImage,
                toggleStyle: toggleStyle,
                store: store
            )

        case .textField(
            let placeholder,
            let label,
            let bind,
            let secure,
            let keyboardType,
            let autocapitalization,
            let autocorrectionDisabled,
            let textFieldStyle,
            let submitLabel,
            let autoFocus,
            let clearButton,
            let onSubmit
        ):
            AGUITextFieldView(
                placeholder: placeholder,
                label: label,
                bind: bind,
                secure: secure,
                keyboardType: keyboardType,
                autocapitalization: autocapitalization,
                autocorrectionDisabled: autocorrectionDisabled,
                textFieldStyle: textFieldStyle,
                submitLabel: submitLabel,
                autoFocus: autoFocus,
                clearButton: clearButton,
                onSubmit: onSubmit,
                style: resolvedStyle,
                store: store,
                actionContext: actionContext
            )

        case .textArea(let placeholder, let bind, let minHeight, let autocorrectionDisabled):
            AGUITextAreaView(
                placeholder: placeholder,
                bind: bind,
                minHeight: minHeight,
                autocorrectionDisabled: autocorrectionDisabled,
                style: resolvedStyle,
                store: store
            )

        case .picker(let label, let options, let optionsBind, let placeholder, let bind, let pickerStyle):
            AGUIPickerView(
                label: label,
                options: options,
                optionsBind: optionsBind,
                placeholder: placeholder,
                bind: bind,
                pickerStyle: pickerStyle,
                store: store
            )

        case .datePicker(let label, let bind, let displayedComponents, let datePickerStyle, let minDate, let maxDate):
            AGUIDatePickerView(
                label: label,
                bind: bind,
                displayedComponents: displayedComponents,
                datePickerStyle: datePickerStyle,
                minDate: minDate,
                maxDate: maxDate,
                store: store
            )

        case .slider(let bind, let minValue, let maxValue, let step, let label):
            AGUISliderView(
                bind: bind,
                minValue: minValue,
                maxValue: maxValue,
                step: step,
                label: label,
                store: store
            )

        case .link(let label, let url, let artifactId, let systemImage):
            AGUILinkView(
                label: label,
                url: url,
                artifactId: artifactId,
                systemImage: systemImage,
                artifacts: document.artifacts,
                store: store,
                scope: actionContext.scope
            )

        case .map(
            let latitude,
            let longitude,
            let latitudeDelta,
            let longitudeDelta,
            let markers,
            let markersBind,
            let polylines,
            let polylinesBind,
            let mapStyle,
            let interactionModes,
            let cameraMode,
            let regionBind,
            let showsUserLocation,
            let showsUserLocationButton,
            let showsCompass,
            let bottomInset
        ):
            AGUIMapView(
                latitude: latitude,
                longitude: longitude,
                latitudeDelta: latitudeDelta,
                longitudeDelta: longitudeDelta,
                markers: markers,
                markersBind: markersBind,
                polylines: polylines,
                polylinesBind: polylinesBind,
                mapStyle: mapStyle,
                interactionModes: interactionModes,
                cameraMode: cameraMode,
                regionBind: regionBind,
                showsUserLocation: showsUserLocation,
                showsUserLocationButton: showsUserLocationButton,
                showsCompass: showsCompass,
                bottomInset: bottomInset,
                document: document,
                style: resolvedStyle,
                store: store,
                scope: actionContext.scope,
                permissionManager: actionContext.permissionManager ?? .shared
            )

        case .webView(let url, let artifactId, let allowsBackForward):
            AGUIWebNodeView(
                url: url,
                artifactId: artifactId,
                allowsBackForwardNavigationGestures: allowsBackForward,
                style: resolvedStyle,
                artifacts: document.artifacts,
                store: store
            )

        case .progressView(let label, let value, let valueBind, let total, let progressStyle, let tint):
            AGUIProgressView(
                label: label,
                value: value,
                valueBind: valueBind,
                total: total,
                progressStyle: progressStyle,
                tint: tint,
                store: store,
                scope: actionContext.scope
            )

        case .blockRef(let ref, let props, let fallback):
            renderBlockRef(ref: ref, props: props, fallback: fallback)

        case .skeleton(let shape, let lines, let lineSpacing, let width, let height, let cornerRadius):
            AGUISkeletonView(
                shape: shape,
                lines: lines,
                lineSpacing: lineSpacing,
                width: width,
                height: height,
                cornerRadius: cornerRadius
            )

        case .unknown(let type):
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text("Unsupported component: \"\(type)\"")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(10)
            .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.orange.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [4]))
            )
        }
    }

    @ViewBuilder
    private func renderBlockRef(
        ref: String,
        props: [String: AGUIValue]?,
        fallback: AGUINode?
    ) -> some View {
        let resolvedRef = store.interpolate(ref, scope: actionContext.scope)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if !visitedBlockRefs.contains(resolvedRef),
           let targetNode = document.blocks[resolvedRef]
                ?? (actionContext.blockResolver?.cache ?? .shared).cachedNode(id: resolvedRef) {
            let childContext = makeBlockRefContext(props: props)
            AGUINodeView(
                node: targetNode,
                document: document,
                store: store,
                actionContext: childContext,
                resourceBundle: resourceBundle,
                visitedBlockRefs: visitedBlockRefs.union([resolvedRef])
            )
        } else if let fallback {
            AGUINodeView(
                node: fallback,
                document: document,
                store: store,
                actionContext: actionContext,
                resourceBundle: resourceBundle,
                visitedBlockRefs: visitedBlockRefs
            )
        } else {
            EmptyView()
        }
    }

    private func makeBlockRefContext(props: [String: AGUIValue]?) -> AGUIActionExecutionContext {
        guard let props, !props.isEmpty else {
            return actionContext
        }
        var resolvedProps: [String: AGUIValue] = [:]
        resolvedProps.reserveCapacity(props.count)
        for (key, value) in props {
            if case .string(let template) = value, template.contains("{{") {
                resolvedProps[key] = .string(store.interpolate(template, scope: actionContext.scope))
            } else {
                resolvedProps[key] = value
            }
        }
        var childContext = actionContext
        childContext.scope = actionContext.scope.merging(.props(resolvedProps))
        return childContext
    }

    @ViewBuilder
    private func renderChildren(_ children: [AGUINode]) -> some View {
        ForEach(Array(children.enumerated()), id: \.offset) { _, child in
            AGUINodeView(
                node: child,
                document: document,
                store: store,
                actionContext: actionContext,
                resourceBundle: resourceBundle,
                visitedBlockRefs: visitedBlockRefs
            )
        }
    }
}

private struct OptionalTapActionModifier: ViewModifier {
    let actions: [AGUIAction]?
    let isDisabled: Bool
    let store: AGUIStateStore
    let actionContext: AGUIActionExecutionContext

    @ViewBuilder
    func body(content: Content) -> some View {
        if let actions, !actions.isEmpty {
            content
                .contentShape(Rectangle())
                .onTapGesture {
                    guard !isDisabled else { return }
                    AGUIKeyboard.dismiss()
                    store.execute(actions, context: actionContext)
                }
        } else {
            content
        }
    }
}

private struct OptionalLongPressTooltipModifier: ViewModifier {
    let tooltip: AGUILongPressTooltip?
    let isDisabled: Bool
    let store: AGUIStateStore
    let actionContext: AGUIActionExecutionContext

    @State private var isPresented = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if let tooltip, !tooltip.actions.isEmpty {
            content
                .simultaneousGesture(
                    LongPressGesture(minimumDuration: 0.45)
                        .onEnded { _ in
                            guard !isDisabled else { return }
                            #if os(iOS)
                            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                            #endif
                            isPresented = true
                        }
                )
                .popover(isPresented: $isPresented) {
                    VStack(alignment: .leading, spacing: 4) {
                        if let title = tooltip.title, !title.isEmpty {
                            Text(store.interpolate(title, scope: actionContext.scope))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 12)
                                .padding(.top, 8)
                                .padding(.bottom, 2)
                            Divider()
                        }
                        ForEach(Array(tooltip.actions.enumerated()), id: \.offset) { index, item in
                            Button(role: item.role?.swiftUIRole) {
                                isPresented = false
                                store.execute(item.actions, context: actionContext)
                            } label: {
                                HStack(spacing: 10) {
                                    if let systemImage = item.systemImage, !systemImage.isEmpty {
                                        Image(systemName: store.interpolate(systemImage, scope: actionContext.scope))
                                            .frame(width: 18)
                                    }
                                    Text(store.interpolate(item.label, scope: actionContext.scope))
                                        .font(.subheadline.weight(.medium))
                                    Spacer(minLength: 8)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if index < tooltip.actions.count - 1 {
                                Divider()
                            }
                        }
                    }
                    .frame(minWidth: 190)
                    .padding(.vertical, 4)
                    .presentationCompactAdaptation(.popover)
                }
        } else {
            content
        }
    }
}

private struct OptionalContextMenuModifier: ViewModifier {
    let items: [AGUIMenuAction]?
    let isDisabled: Bool
    let store: AGUIStateStore
    let actionContext: AGUIActionExecutionContext

    @ViewBuilder
    func body(content: Content) -> some View {
        if let items, !items.isEmpty, !isDisabled {
            content.contextMenu {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    let label = store.interpolate(item.label, scope: actionContext.scope)
                    Button(role: item.role?.swiftUIRole) {
                        store.execute(item.actions, context: actionContext)
                    } label: {
                        if let systemImage = item.systemImage, !systemImage.isEmpty {
                            Label(label, systemImage: store.interpolate(systemImage, scope: actionContext.scope))
                        } else {
                            Text(label)
                        }
                    }
                }
            }
        } else {
            content
        }
    }
}

private struct OptionalTransitionModifier: ViewModifier {
    let transition: AGUITransition?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let transition {
            content.transition(transition.swiftUITransition)
        } else {
            content
        }
    }
}

private struct OptionalStyleAnimationModifier: ViewModifier {
    let animation: AGUIAnimation?
    let value: AGUIStyle

    @ViewBuilder
    func body(content: Content) -> some View {
        if let animation {
            content.animation(animation.swiftUIAnimation, value: value)
        } else {
            content
        }
    }
}

private struct OptionalVisibilityAnimationModifier: ViewModifier {
    let animation: AGUIAnimation?
    let isVisible: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if let animation {
            content.animation(animation.swiftUIAnimation, value: isVisible)
        } else {
            content
        }
    }
}

private struct OptionalStyleModifier: ViewModifier {
    let style: AGUIStyle
    let enabled: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.aguiStyle(style)
        } else {
            content
        }
    }
}

struct OptionalRefreshableModifier: ViewModifier {
    let actions: [AGUIAction]?
    let store: AGUIStateStore
    let actionContext: AGUIActionExecutionContext
    var applyListClearance: Bool = false

    @State private var isRefreshing: Bool = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if let actions, !actions.isEmpty {
            content
                .modifier(OptionalListRefreshTopMarginModifier(
                    enabled: applyListClearance,
                    isRefreshing: isRefreshing
                ))
                .refreshable {
                    withAnimation(.snappy(duration: 0.2)) {
                        isRefreshing = true
                    }
                    store.execute(actions, context: actionContext)
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    withAnimation(.snappy(duration: 0.2)) {
                        isRefreshing = false
                    }
                }
        } else {
            content
        }
    }
}

private struct OptionalListRefreshTopMarginModifier: ViewModifier {
    let enabled: Bool
    let isRefreshing: Bool

    @ViewBuilder
    func body(content: Content) -> some View {
        if enabled {
            content.contentMargins(
                .top,
                AGUIListRefreshLayout.topContentMargin(hasRefresh: true, isRefreshing: isRefreshing),
                for: .scrollContent
            )
        } else {
            content
        }
    }
}
