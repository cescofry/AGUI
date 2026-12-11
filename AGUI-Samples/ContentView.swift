import SwiftUI

struct GreetingProvider {
    static let title = "ADUI - Agent Driven UI"

    static func greeting(tapCount: Int) -> String {
        if tapCount == 0 {
            return "AGUI-Samples multiplatform SwiftUI app"
        }
        return "Tapped \(tapCount) \(tapCount == 1 ? "time" : "times")"
    }
}

struct ContentView: View {
    @State private var tapCount = 0

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "hammer.circle.fill")
                .font(.system(size: 48))
                .foregroundStyle(.tint)

            Text(GreetingProvider.title)
                .font(.title2)
                .fontWeight(.semibold)

            Text(GreetingProvider.greeting(tapCount: tapCount))
                .foregroundStyle(.secondary)

            Button("Increment") {
                tapCount += 1
            }
            .buttonStyle(.borderedProminent)

            if let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
               let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String {
                Text("v\(version) (\(build))")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(24)
    }
}

#Preview {
    ContentView()
}
