import XCTest
@testable import AGUI_Samples

final class AGUI_SamplesTests: XCTestCase {
    func testInitialGreeting() {
        XCTAssertEqual(GreetingProvider.title, "ADUI - Agent Driven UI")
        XCTAssertEqual(GreetingProvider.greeting(tapCount: 0), "AGUI-Samples multiplatform SwiftUI app")
    }

    func testSingularAndPluralTapGreeting() {
        XCTAssertEqual(GreetingProvider.greeting(tapCount: 1), "Tapped 1 time")
        XCTAssertEqual(GreetingProvider.greeting(tapCount: 3), "Tapped 3 times")
    }
}
