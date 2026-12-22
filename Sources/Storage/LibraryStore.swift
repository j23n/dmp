import Foundation
import Model

/// Everything the app keeps, on this device, in one folder of plain files:
///
///     settings.json
///     accounts.json          the mailboxes, without passwords
///     queue.json             the removal queue
///     unclear.json           filed mails whose company the person still has to name
///     cases/<id>/case.json
///     cases/<id>/mail/<mail id>.eml    each mail's complete original
///     cases/<id>/photo/<note id>.jpg   a photo of a letter
///
/// Files are replaced in one step, so a crash leaves the old version or the new one.
public actor LibraryStore {
    public let folder: URL
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    /// - Parameter folder: Created when it's missing.
    public init(folder: URL) throws {
        self.folder = folder
        encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: folder.appending(path: "cases"), withIntermediateDirectories: true)
    }

    // MARK: Settings, mailboxes and the queue

    public func settings() throws -> AppSettings { try read("settings.json") ?? AppSettings() }
    public func save(_ settings: AppSettings) throws { try write(settings, "settings.json") }

    public func accounts() throws -> [MailAccount] { try read("accounts.json") ?? [] }
    public func save(_ accounts: [MailAccount]) throws { try write(accounts, "accounts.json") }

    public func queue() throws -> [QueueItem] { try read("queue.json") ?? [] }
    public func save(_ queue: [QueueItem]) throws { try write(queue, "queue.json") }

    public func unclearMails() throws -> [UnclearMail] { try read("unclear.json") ?? [] }
    public func save(_ mails: [UnclearMail]) throws { try write(mails, "unclear.json") }

    // MARK: Cases

    /// Every case, newest first. One that can't be read is reported and doesn't hide the others.
    public func cases() throws -> (cases: [PrivacyCase], unreadable: [String]) {
        var cases: [PrivacyCase] = []
        var unreadable: [String] = []
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.appending(path: "cases").path(percentEncoded: false))
        for name in names.sorted() where UUID(uuidString: name) != nil {
            do {
                if let item: PrivacyCase = try read("cases/\(name)/case.json") { cases.append(item) }
            } catch {
                unreadable.append(name)
            }
        }
        return (cases.sorted { ($0.createdAt, $0.reference) > ($1.createdAt, $1.reference) }, unreadable)
    }

    public func privacyCase(_ id: PrivacyCase.ID) throws -> PrivacyCase? { try read("\(path(id))/case.json") }

    public func save(_ item: PrivacyCase) throws {
        try FileManager.default.createDirectory(at: folder.appending(path: "\(path(item.id))/mail"), withIntermediateDirectories: true)
        try write(item, "\(path(item.id))/case.json")
    }

    /// Changes a case in one step, so a check of the mailbox and the person's own changes can't undo
    /// each other. Returns the case as saved, or nil when it's gone.
    @discardableResult
    public func update(_ id: PrivacyCase.ID, _ change: @Sendable (inout PrivacyCase) throws -> Void) throws -> PrivacyCase? {
        guard var item = try privacyCase(id) else { return nil }
        let before = item
        try change(&item)
        if item != before { try save(item) }
        return item
    }

    @discardableResult
    public func updateAccount(_ id: MailAccount.ID, _ change: @Sendable (inout MailAccount) -> Void) throws -> MailAccount? {
        var list = try accounts()
        guard let index = list.firstIndex(where: { $0.id == id }) else { return nil }
        change(&list[index])
        try save(list)
        return list[index]
    }

    @discardableResult
    public func updateQueue(_ change: @Sendable (inout [QueueItem]) -> Void) throws -> [QueueItem] {
        var items = try queue()
        change(&items)
        try save(items)
        return items
    }

    /// Saves a mail's original, before the case that names it: a case never points to a copy that
    /// isn't there.
    public func save(original data: Data, of mail: CaseMail.ID, in id: PrivacyCase.ID) throws {
        try FileManager.default.createDirectory(at: folder.appending(path: "\(path(id))/mail"), withIntermediateDirectories: true)
        try data.write(to: originalURL(of: mail, in: id), options: Self.writingOptions)
    }

    public func original(of mail: CaseMail.ID, in id: PrivacyCase.ID) -> Data? {
        try? Data(contentsOf: originalURL(of: mail, in: id))
    }

    public func removeOriginal(of mail: CaseMail.ID, in id: PrivacyCase.ID) throws {
        let url = originalURL(of: mail, in: id)
        if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { try FileManager.default.removeItem(at: url) }
    }

    /// Deletes a case and its copies. The mailbox isn't touched.
    public func deleteCase(_ id: PrivacyCase.ID) throws {
        let url = folder.appending(path: path(id))
        if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) { try FileManager.default.removeItem(at: url) }
    }

    /// Everything the app keeps about a case.
    public nonisolated func caseURL(_ id: PrivacyCase.ID) -> URL { folder.appending(path: "cases/\(id.uuidString)", directoryHint: .isDirectory) }

    public nonisolated func originalURL(of mail: CaseMail.ID, in id: PrivacyCase.ID) -> URL {
        folder.appending(path: "cases/\(id.uuidString)/mail/\(mail.uuidString).eml")
    }

    public func save(photo data: Data, of note: CaseNote.ID, in id: PrivacyCase.ID) throws {
        try FileManager.default.createDirectory(at: folder.appending(path: "\(path(id))/photo"), withIntermediateDirectories: true)
        try data.write(to: photoURL(of: note, in: id), options: Self.writingOptions)
    }

    public nonisolated func photoURL(of note: CaseNote.ID, in id: PrivacyCase.ID) -> URL {
        folder.appending(path: "cases/\(id.uuidString)/photo/\(note.uuidString).jpg")
    }

    // MARK: Files

    private func path(_ id: PrivacyCase.ID) -> String { "cases/\(id.uuidString)" }

    private func read<Value: Decodable>(_ name: String) throws -> Value? {
        let url = folder.appending(path: name)
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return nil }
        return try decoder.decode(Value.self, from: Data(contentsOf: url))
    }

    private func write(_ value: some Encodable, _ name: String) throws {
        try encoder.encode(value).write(to: folder.appending(path: name), options: Self.writingOptions)
    }

    /// Encrypted while the device hasn't been unlocked since it started. After that a background check
    /// can still read and write.
    private static var writingOptions: Data.WritingOptions {
        #if os(iOS)
        [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        .atomic
        #endif
    }
}
