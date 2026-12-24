import Foundation
import Model
import Storage
import Testing

/// Adds a number to every byte, and to a mark that tells whether the key fits.
private struct ShiftCipher: FileCipher {
    struct Mismatch: Error {}
    let key: UInt8
    func encrypt(_ data: Data) -> Data { Data(([0] + data).map { $0 &+ key }) }
    func decrypt(_ data: Data) throws -> Data {
        let plain = data.map { $0 &- key }
        guard plain.first == 0 else { throw Mismatch() }
        return Data(plain.dropFirst())
    }
}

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

    func files() throws -> [String: Data] {
        let names = try FileManager.default.subpathsOfDirectory(atPath: folder.path).filter { $0.contains(".") }
        return try Dictionary(uniqueKeysWithValues: names.map { ($0, try Data(contentsOf: folder.appending(path: $0))) })
    }

    /// A library with one of each kind of file.
    func fill() async throws -> (item: PrivacyCase, note: CaseNote.ID) {
        let item = make(), note = UUID()
        let store = try LibraryStore(folder: folder, cipher: ShiftCipher(key: 1))
        try await store.save(AppSettings(fullName: "Ada", emails: ["a@b.cd"], countryCode: "ie"))
        try await store.save(item)
        try await store.save(original: Data("mail from Ada".utf8), of: item.mails[0].id, in: item.id)
        try await store.save(photo: Data("photo of Ada".utf8), of: note, in: item.id)
        return (item, note)
    }

    @Test func noFileIsReadableInTheFolder() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try await fill()
        let files = try files()
        #expect(files.count == 4)
        for (name, data) in files { #expect(data.range(of: Data("Ada".utf8)) == nil, "\(name)") }
        #expect(try LibraryStore.hasEncryptedFiles(in: folder))
    }

    @Test func anExportIsReadable() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (item, note) = try await fill()
        let store = try LibraryStore(folder: folder, cipher: ShiftCipher(key: 1))
        let everything = try await store.export()
        #expect(everything.files.count == 4 && everything.unreadable.isEmpty)
        #expect(everything.files["cases/\(item.id.uuidString)/photo/\(note.uuidString).jpg"] == Data("photo of Ada".utf8))
        let one = try await store.export(item.id)
        #expect(Set(one.files.keys) == ["case.json", "mail/\(item.mails[0].id.uuidString).eml", "photo/\(note.uuidString).jpg"])

        try Data("{".utf8).write(to: folder.appending(path: "settings.json"))
        #expect(try await store.export().unreadable == ["settings.json"])
    }

    @Test func plainFilesOfAnEarlierVersionAreEncrypted() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (item, note) = try await fill()
        let plain = try await LibraryStore(folder: folder, cipher: ShiftCipher(key: 1)).export().files
        // One file is encrypted already, as after a move that was interrupted.
        for (name, data) in plain where name != "settings.json" { try data.write(to: folder.appending(path: name)) }
        try Data("Ada".utf8).write(to: folder.appending(path: "notes.txt"))

        let store = try LibraryStore(folder: folder, cipher: ShiftCipher(key: 1))
        #expect(try await store.cases().cases == [item])
        #expect(try await store.settings().fullName == "Ada")
        #expect(await store.original(of: item.mails[0].id, in: item.id) == Data("mail from Ada".utf8))
        #expect(await store.photo(of: note, in: item.id) == Data("photo of Ada".utf8))
        let files = try files()
        #expect(files.filter { $0.value.range(of: Data("Ada".utf8)) != nil }.map(\.key) == ["notes.txt"])
    }

    @Test func anotherKeyChangesNothing() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        _ = try await fill()
        try Data("[]".utf8).write(to: folder.appending(path: "queue.json"))
        let before = try files()
        #expect(throws: LibraryError.wrongKey) { try LibraryStore(folder: folder, cipher: ShiftCipher(key: 2)) }
        #expect(try files() == before)
    }

    @Test func aFolderWithoutEncryptedFilesNeedsNoKey() throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(try !LibraryStore.hasEncryptedFiles(in: folder))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("[]".utf8).write(to: folder.appending(path: "queue.json"))
        #expect(try !LibraryStore.hasEncryptedFiles(in: folder))
    }

    /// An empty library next to the one that `fill` made, and what that one exports.
    func export(changing change: (inout PrivacyCase) -> Void = { _ in }) async throws -> (files: [String: Data], item: PrivacyCase, note: CaseNote) {
        let old = try LibraryStore(folder: folder.appending(path: "old"), cipher: ShiftCipher(key: 1))
        let note = CaseNote(date: date, text: "", hasPhoto: true)
        var item = make()
        item.notes = [note]
        change(&item)
        let server = MailAccount.Server(host: "imap.example.org", port: 993, security: .tls, username: "a")
        try await old.save([MailAccount(id: item.mailboxID, address: "Ada@example.org", incoming: server, outgoing: server, savesSentMail: false)])
        try await old.save(AppSettings(fullName: "Ada", emails: ["a@b.cd"], countryCode: "ie"))
        try await old.save([QueueItem(companyName: "B", domain: "b.example", source: .manual, addedAt: date), QueueItem(companyName: "Ä", domain: "example.org", source: .manual, addedAt: date)])
        try await old.save(item)
        try await old.save(original: Data("mail".utf8), of: item.mails[0].id, in: item.id)
        try await old.save(photo: Data("photo".utf8), of: note.id, in: item.id)
        return (try await old.export().files, item, note)
    }

    @Test func anExportFillsAnEmptyLibrary() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (files, item, note) = try await export()
        let store = try LibraryStore(folder: folder.appending(path: "new"), cipher: ShiftCipher(key: 2))
        #expect(try await store.add(files) == LibraryImport(added: 1, needsMailbox: true))
        #expect(try await store.cases().cases == [item])
        #expect(await store.original(of: item.mails[0].id, in: item.id) == Data("mail".utf8))
        #expect(await store.photo(of: note.id, in: item.id) == Data("photo".utf8))
        // The company with an open case doesn't go into the queue.
        #expect(try await store.queue().map(\.domain) == ["b.example"])
        // The mailbox waits for its password.
        #expect(try await store.accounts().isEmpty)
        let settings = try await store.settings()
        #expect(settings.fullName == "Ada" && settings.formerMailboxes == ["ada@example.org": item.mailboxID])
        // Again, nothing is new, and nothing doubles.
        #expect(try await store.add(files) == LibraryImport(known: 1))
        #expect(try await store.queue().count == 1)
    }

    @Test func anImportKeepsWhatIsHere() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (files, item, _) = try await export()
        let store = try LibraryStore(folder: folder.appending(path: "new"), cipher: ShiftCipher(key: 2))
        let server = MailAccount.Server(host: "x", port: 1, security: .tls, username: "a")
        let mailbox = MailAccount(address: "ada@example.org", incoming: server, outgoing: server, savesSentMail: true)
        try await store.save([mailbox])
        try await store.save(AppSettings(fullName: "Ada Lovelace", emails: []))
        #expect(try await store.add(files) == LibraryImport(added: 1))
        #expect(try await store.privacyCase(item.id)?.mailboxID == mailbox.id)
        #expect(try await store.accounts() == [mailbox])
        #expect(try await store.settings().fullName == "Ada Lovelace")

        try await store.update(item.id) { $0.extensionMonths = 2 }
        #expect(try await store.add(files) == LibraryImport(known: 1))
        #expect(try await store.privacyCase(item.id)?.extensionMonths == 2)
    }

    @Test func anImportedMailIsNeverSentByItself() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let (files, item, _) = try await export { item in
            item.mails.append(.init(kind: .request, delivery: .queued, messageID: "2", from: "ada@example.org", to: "b", subject: "s", date: date))
        }
        let store = try LibraryStore(folder: folder.appending(path: "new"), cipher: ShiftCipher(key: 2))
        // An export of one case has no "cases" folder.
        let prefix = "cases/\(item.id.uuidString)/"
        let one = Dictionary(uniqueKeysWithValues: files.filter { $0.key.hasPrefix(prefix) }.map { (String($0.key.dropFirst(prefix.count)), $0.value) })
        #expect(try await store.add(one).added == 1)
        #expect(try await store.privacyCase(item.id)?.mails.map(\.delivery) == [.received, .sending])
    }

    @Test func anotherFolderIsNotImported() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LibraryStore(folder: folder, cipher: ShiftCipher(key: 1))
        await #expect(throws: LibraryError.notAnExport) { try await store.add(["holiday.jpg": Data([1])]) }
        await #expect(throws: LibraryError.notAnExport) { try await store.add(["settings.json": Data("{}".utf8)]) }
        #expect(try files().isEmpty)
    }

    @Test func keepsEverythingAcrossLaunches() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let item = make()
        let store = try LibraryStore(folder: folder, cipher: ShiftCipher(key: 1))
        try await store.save(item)
        try await store.save(original: Data("mail".utf8), of: item.mails[0].id, in: item.id)
        let settings = AppSettings(fullName: "Ada", emails: ["a@b.cd"], countryCode: "ie")
        try await store.save(settings)

        let next = try LibraryStore(folder: folder, cipher: ShiftCipher(key: 1))
        #expect(try await next.cases().cases == [item])
        #expect(await next.original(of: item.mails[0].id, in: item.id) == Data("mail".utf8))
        #expect(try await next.settings() == settings)
        #expect(try await next.queue().isEmpty)
    }

    @Test func deletingACaseDeletesItsCopies() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let item = make()
        let store = try LibraryStore(folder: folder, cipher: ShiftCipher(key: 1))
        try await store.save(item)
        try await store.save(original: Data("mail".utf8), of: item.mails[0].id, in: item.id)
        try await store.deleteCase(item.id)
        #expect(try await store.cases().cases.isEmpty)
        #expect(try files().isEmpty)
        #expect(try await store.update(item.id) { $0.extensionMonths = 1 } == nil)
    }

    @Test func oneBrokenCaseDoesNotHideTheOthers() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try LibraryStore(folder: folder, cipher: ShiftCipher(key: 1))
        let good = make(), broken = make()
        try await store.save(good)
        try await store.save(broken)
        try Data("{".utf8).write(to: folder.appending(path: "cases/\(broken.id.uuidString)/case.json"))
        let result = try await store.cases()
        #expect(result.cases == [good])
        #expect(result.unreadable == [broken.id.uuidString])
    }
}
