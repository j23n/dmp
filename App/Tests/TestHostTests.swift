import Foundation
import Testing
@testable import Deletemeplease

struct TestHostTests {
    /// The app that hosts the tests reads this to leave the person's own library alone.
    @Test func theAppCanTellThatItIsTested() {
        #expect(ProcessInfo.processInfo.environment.keys.contains { $0.hasPrefix("XCTest") })
    }
}
