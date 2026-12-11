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
