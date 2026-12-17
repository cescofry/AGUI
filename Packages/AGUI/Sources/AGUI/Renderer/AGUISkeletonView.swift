import SwiftUI

/// Native animated shimmering placeholder rendered by `type: "skeleton"` nodes inside instant minimal shells.
struct AGUISkeletonView: View {
    let shape: AGUISkeletonShape
    let lines: Int
    let lineSpacing: CGFloat
    let width: CGFloat?
    let height: CGFloat?
    let cornerRadius: CGFloat

    @State private var shimmerPhase: CGFloat = -1.0

    init(
        shape: AGUISkeletonShape? = nil,
        lines: Int? = nil,
        lineSpacing: Double? = nil,
        width: Double? = nil,
        height: Double? = nil,
        cornerRadius: Double? = nil
    ) {
        self.shape = shape ?? .rect
        self.lines = max(lines ?? 3, 1)
        self.lineSpacing = CGFloat(lineSpacing ?? 8)
        self.width = width.map { CGFloat($0) }
        self.height = height.map { CGFloat($0) }
        self.cornerRadius = CGFloat(cornerRadius ?? 8)
    }

    var body: some View {
        Group {
            switch shape {
            case .rect:
                shimmerBlock(cornerRadius: cornerRadius)
                    .frame(width: width, height: height ?? 16)
                    .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)

            case .capsule:
                shimmerCapsule()
                    .frame(width: width, height: height ?? 28)
                    .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)

            case .circle:
                let diameter = width ?? height ?? 44
                shimmerCircle()
                    .frame(width: diameter, height: diameter)

            case .text:
                VStack(alignment: .leading, spacing: lineSpacing) {
                    ForEach(0..<lines, id: \.self) { index in
                        let isTrailingLine = (lines > 1 && index == lines - 1)
                        GeometryReader { proxy in
                            shimmerBlock(cornerRadius: min(cornerRadius, 6))
                                .frame(
                                    width: isTrailingLine ? proxy.size.width * 0.65 : proxy.size.width,
                                    height: height ?? 12
                                )
                        }
                        .frame(height: height ?? 12)
                    }
                }
                .frame(maxWidth: width ?? .infinity, alignment: .leading)
            }
        }
        .accessibilityHidden(true)
        .onAppear {
            withAnimation(.linear(duration: 1.25).repeatForever(autoreverses: false)) {
                shimmerPhase = 2.0
            }
        }
    }

    private func shimmerBlock(cornerRadius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.gray.opacity(0.18))
            .overlay(shimmerOverlay)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    private func shimmerCapsule() -> some View {
        Capsule()
            .fill(Color.gray.opacity(0.18))
            .overlay(shimmerOverlay)
            .clipShape(Capsule())
    }

    private func shimmerCircle() -> some View {
        Circle()
            .fill(Color.gray.opacity(0.18))
            .overlay(shimmerOverlay)
            .clipShape(Circle())
    }

    private var shimmerOverlay: some View {
        GeometryReader { proxy in
            let width = max(proxy.size.width, 40)
            LinearGradient(
                colors: [
                    Color.white.opacity(0.0),
                    Color.white.opacity(0.35),
                    Color.white.opacity(0.0)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: width * 0.7)
            .offset(x: shimmerPhase * width)
        }
    }
}
