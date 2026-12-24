import Foundation
import Model
import Storage
import Testing
@testable import Deletemeplease

struct LibraryCipherTests {
    @Test func onlyItsOwnKeyOpensAFile() throws {
        let cipher = LibraryCipher(), text = Data("Ada Lovelace".utf8)
        var file = try cipher.encrypt(text)
        #expect(file.range(of: text) == nil)
        #expect(try cipher.decrypt(file) == text)
        #expect(throws: (any Error).self) { try LibraryCipher().decrypt(file) }
        file[file.count - 1] ^= 1
        #expect(throws: (any Error).self) { try cipher.decrypt(file) }
    }

    @Test func anExportIsAReadableFolder() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString), copy = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { for url in [folder, copy] { try? FileManager.default.removeItem(at: url) } }
        let store = try LibraryStore(folder: folder, cipher: LibraryCipher())
        let item = UUID(), mail = UUID()
        try await store.save(AppSettings(fullName: "Ada", emails: ["ada@example.net"], countryCode: "ie"))
        try await store.save(original: Data("Dear Ada".utf8), of: mail, in: item)

        let export = try await store.export()
        try ExportedFolder(files: export.files, isComplete: export.unreadable.isEmpty).wrapper.write(to: copy, originalContentsURL: nil)

        #expect(try String(contentsOf: copy.appending(path: "settings.json"), encoding: .utf8).contains("Ada"))
        #expect(try Data(contentsOf: copy.appending(path: "cases/\(item.uuidString)/mail/\(mail.uuidString).eml")) == Data("Dear Ada".utf8))
    }
}
