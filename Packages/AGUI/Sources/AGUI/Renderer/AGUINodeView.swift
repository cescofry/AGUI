import SwiftUI

// TODO: Add lightweight SwiftUI UI/snapshot tests (e.g. UIHostingController or XCUITest)
// once additional layout containers (`list`, `table`, `tabs`) are implemented.
struct AGUINodeView: View {
    let node: AGUINode
    let document: AGUIDocument
    let store: AGUIStateStore
    let actionContext: AGUIActionExecutionContext
    let resourceBundle: Bundle

    var body: some View {
        if let condition = node.visibleWhen, !store.evaluateCondition(condition) {
            EmptyView()
        } else {
            let resolvedStyle = document.resolvedStyle(for: node, store: store)
            let isDisabled = node.disabledWhen.map { store.evaluateCondition($0) } ?? false
            renderKind(resolvedStyle: resolvedStyle)
                .aguiStyle(resolvedStyle)
                .modifier(OptionalTapActionModifier(
                    actions: node.onTap,
                    isDisabled: isDisabled,
                    store: store,
                    actionContext: actionContext
                ))
                .disabled(isDisabled)
        }
    }

    @ViewBuilder
    private func renderKind(resolvedStyle: AGUIStyle) -> some View {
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

        case .spacer(let minLength):
            Spacer(minLength: minLength.map { CGFloat($0) })

        case .text(let template, let lineLimit, let multilineAlignment):
            Text(store.interpolate(template))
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
                resourceBundle: resourceBundle
            )

        case .button(let label, let systemImage, let actions, let role):
            let resolvedLabel = store.interpolate(label)
            Button(role: role?.swiftUIRole) {
                store.execute(actions, context: actionContext)
            } label: {
                Group {
                    if let systemImage {
                        Label(resolvedLabel, systemImage: systemImage)
                    } else {
                        Text(resolvedLabel)
                    }
                }
                .frame(
                    maxWidth: resolvedStyle.maxWidth?.cgFloatValue,
                    alignment: resolvedStyle.frameAlignment?.swiftUIAlignment ?? .center
                )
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
                store: store
            )

        case .map(let latitude, let longitude, let latitudeDelta, let longitudeDelta, let markers, let mapStyle, let interactionModes):
            AGUIMapView(
                latitude: latitude,
                longitude: longitude,
                latitudeDelta: latitudeDelta,
                longitudeDelta: longitudeDelta,
                markers: markers,
                mapStyle: mapStyle,
                interactionModes: interactionModes,
                style: resolvedStyle,
                store: store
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
                store: store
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
    private func renderChildren(_ children: [AGUINode]) -> some View {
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
                    store.execute(actions, context: actionContext)
                }
        } else {
            content
        }
    }
}
