import Foundation
import Testing

struct GermanTests {
    /// `make check-strings` finds missing translations. This checks that they reach the app.
    @Test func theAppSpeaksGerman() throws {
        let path = try #require(Bundle.main.path(forResource: "de", ofType: "lproj"))
        let german = try #require(Bundle(path: path))
        #expect(german.localizedString(forKey: "Connect a mailbox", value: nil, table: nil) == "Postfach verbinden")
    }
}
