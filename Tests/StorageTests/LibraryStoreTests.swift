import Foundation
import Model
import Storage
import Testing

struct LibraryStoreTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let date = Date(timeIntervalSince1970: 1_800_000_000)

    func make() -> PrivacyCase {
        PrivacyCase(
            reference: "PR-BCD2345", company: .init(name: "Ä", domain: "example.org", email: "p@example.org"), right: .access, language: .german,
            requester: .init(fullName: "Ada", accountEmails: ["a@b.cd"]), mailboxID: UUID(), createdAt: date,
            mails: [.init(kind: .reply, delivery: .received, messageID: "1", from: "a", to: "b", subject: "s", date: date, replyKind: .refuses, labeledBy: .model)]
        )
    }

    @Test func keepsEverythingAcrossLaunches() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let item = make()
        let store = try LibraryStore(folder: folder)
        try await store.save(item)
        try await store.save(original: Data("mail".utf8), of: item.mails[0].id, in: item.id)
        let settings = AppSettings(fullName: "Ada", emails: ["a@b.cd"], countryCode: "ie")
        try await store.save(settings)

        let next = try LibraryStore(folder: folder)
        #expect(try await next.cases().cases == [item])
        #expect(await next.original(of: item.mails[0].id, in: item.id) == Data("mail".utf8))
        #expect(try await next.settings() == settings)
        #expect(try await next.queue().isEmpty)
    }

    @Test func deletingACaseDeletesItsCopies() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let item = make()
        let store = try LibraryStore(folder: folder)
        try await store.save(item)
        try await store.save(original: Data("mail".utf8), of: item.mails[0].id, in: item.id)
        try await store.deleteCase(item.id)
        #expect(try await store.cases().cases.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: store.originalURL(of: item.mails[0].id, in: item.id).path))
        #expect(try await store.update(item.id) { $0.extensionMonths = 1 } == nil)
    }

    @Test func oneBrokenCaseDoesNotHideTheOthers() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LibraryStore(folder: folder)
        let good = make(), broken = make()
        try await store.save(good)
        try await store.save(broken)
        try Data("{".utf8).write(to: folder.appending(path: "cases/\(broken.id.uuidString)/case.json"))
        let result = try await store.cases()
        #expect(result.cases == [good])
        #expect(result.unreadable == [broken.id.uuidString])
    }
}
