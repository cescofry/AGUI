import SwiftUI

struct AGUINodeView: View {
    let node: AGUINode
    let document: AGUIDocument
    let store: AGUIStateStore
    let actionRegistry: AGUIActionRegistry?
    let resourceBundle: Bundle

    var body: some View {
        if let condition = node.visibleWhen, !store.evaluateCondition(condition) {
            EmptyView()
        } else {
            let resolvedStyle = document.resolvedStyle(for: node)
            renderKind(resolvedStyle: resolvedStyle)
                .aguiStyle(resolvedStyle)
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

        case .image(let artifactId, let systemName, let contentMode, let renderingMode):
            AGUIArtifactImageView(
                artifactId: artifactId,
                systemName: systemName,
                contentMode: contentMode,
                renderingMode: renderingMode,
                style: resolvedStyle,
                artifacts: document.artifacts,
                resourceBundle: resourceBundle
            )

        case .button(let label, let systemImage, let actions, let role, let disabledWhen):
            let resolvedLabel = store.interpolate(label)
            let isDisabled = disabledWhen.map { store.evaluateCondition($0) } ?? false
            Button(role: role?.swiftUIRole) {
                store.execute(actions, registry: actionRegistry)
            } label: {
                if let systemImage {
                    Label(resolvedLabel, systemImage: systemImage)
                } else {
                    Text(resolvedLabel)
                }
            }
            .aguiButtonStyle(resolvedStyle.buttonStyle)
            .disabled(isDisabled)

        case .divider:
            Divider()

        case .toggle(let label, let bind, let systemImage, let toggleStyle, let disabledWhen):
            AGUIToggleView(
                label: label,
                bind: bind,
                systemImage: systemImage,
                toggleStyle: toggleStyle,
                disabledWhen: disabledWhen,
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
            let disabledWhen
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
                disabledWhen: disabledWhen,
                style: resolvedStyle,
                store: store
            )

        case .textArea(let placeholder, let bind, let minHeight, let autocorrectionDisabled, let disabledWhen):
            AGUITextAreaView(
                placeholder: placeholder,
                bind: bind,
                minHeight: minHeight,
                autocorrectionDisabled: autocorrectionDisabled,
                disabledWhen: disabledWhen,
                style: resolvedStyle,
                store: store
            )

        case .picker(let label, let options, let bind, let pickerStyle, let disabledWhen):
            AGUIPickerView(
                label: label,
                options: options,
                bind: bind,
                pickerStyle: pickerStyle,
                disabledWhen: disabledWhen,
                store: store
            )

        case .datePicker(let label, let bind, let displayedComponents, let datePickerStyle, let minDate, let maxDate, let disabledWhen):
            AGUIDatePickerView(
                label: label,
                bind: bind,
                displayedComponents: displayedComponents,
                datePickerStyle: datePickerStyle,
                minDate: minDate,
                maxDate: maxDate,
                disabledWhen: disabledWhen,
                store: store
            )

        case .slider(let bind, let minValue, let maxValue, let step, let label, let disabledWhen):
            AGUISliderView(
                bind: bind,
                minValue: minValue,
                maxValue: maxValue,
                step: step,
                label: label,
                disabledWhen: disabledWhen,
                store: store
            )

        case .link(let label, let url, let artifactId, let systemImage, let disabledWhen):
            AGUILinkView(
                label: label,
                url: url,
                artifactId: artifactId,
                systemImage: systemImage,
                disabledWhen: disabledWhen,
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
                actionRegistry: actionRegistry,
                resourceBundle: resourceBundle
            )
        }
    }
}
