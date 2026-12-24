import Foundation
import Model

/// Everything the app keeps, on this device, in one folder of encrypted files:
///
///     settings.json
///     accounts.json          the mailboxes, without passwords
///     queue.json             the removal queue
///     unclear.json           filed mails whose company the person still has to name
///     cases/<id>/case.json
///     cases/<id>/mail/<mail id>.eml    each mail's complete original
///     cases/<id>/photo/<note id>.jpg   a photo of a letter
///
/// Each file is `header`, then its contents as `FileCipher` encrypts them. Files are replaced in one step,
/// so a crash leaves the old version or the new one.
public actor LibraryStore {
    private let folder: URL
    private let cipher: any FileCipher
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    /// Encrypts the files that earlier versions of the app saved without encryption.
    ///
    /// - Parameter folder: Created when it's missing.
    /// - Throws: `LibraryError.wrongKey` when the cipher opens none of the files.
    public init(folder: URL, cipher: any FileCipher) throws {
        self.folder = folder
        self.cipher = cipher
        encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        try FileManager.default.createDirectory(at: folder.appending(path: "cases"), withIntermediateDirectories: true)
        try Self.checkKey(folder, cipher)
        try Self.encryptPlainFiles(folder, cipher)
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
        try Self.write(data, to: originalURL(of: mail, in: id), cipher)
    }

    public func original(of mail: CaseMail.ID, in id: PrivacyCase.ID) -> Data? {
        try? Self.contents(of: originalURL(of: mail, in: id), cipher)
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

    public func save(photo data: Data, of note: CaseNote.ID, in id: PrivacyCase.ID) throws {
        try FileManager.default.createDirectory(at: folder.appending(path: "\(path(id))/photo"), withIntermediateDirectories: true)
        try Self.write(data, to: photoURL(of: note, in: id), cipher)
    }

    public func photo(of note: CaseNote.ID, in id: PrivacyCase.ID) -> Data? {
        try? Self.contents(of: photoURL(of: note, in: id), cipher)
    }

    // MARK: Export

    /// The readable contents of a case's files, or of every file, by their path in the folder. Files that
    /// can't be read are listed, so an export can say what it lacks.
    public func export(_ id: PrivacyCase.ID? = nil) throws -> (files: [String: Data], unreadable: [String]) {
        let folder = id.map { self.folder.appending(path: path($0)) } ?? self.folder
        var files: [String: Data] = [:]
        var unreadable: [String] = []
        for name in try Self.fileNames(in: folder) {
            do { files[name] = try Self.contents(of: folder.appending(path: name), cipher) } catch { unreadable.append(name) }
        }
        return (files, unreadable)
    }

    // MARK: Files

    private func path(_ id: PrivacyCase.ID) -> String { "cases/\(id.uuidString)" }

    private func originalURL(of mail: CaseMail.ID, in id: PrivacyCase.ID) -> URL { folder.appending(path: "\(path(id))/mail/\(mail.uuidString).eml") }

    private func photoURL(of note: CaseNote.ID, in id: PrivacyCase.ID) -> URL { folder.appending(path: "\(path(id))/photo/\(note.uuidString).jpg") }

    private func read<Value: Decodable>(_ name: String) throws -> Value? {
        let url = folder.appending(path: name)
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return nil }
        return try decoder.decode(Value.self, from: Self.contents(of: url, cipher))
    }

    private func write(_ value: some Encodable, _ name: String) throws {
        try Self.write(encoder.encode(value), to: folder.appending(path: name), cipher)
    }

    // MARK: Encryption

    /// Starts every encrypted file. No JSON, mail or JPEG begins with these bytes.
    private static let header = Data([0x89]) + Data("DMP1".utf8)

    private static func write(_ data: Data, to url: URL, _ cipher: any FileCipher) throws {
        try (header + cipher.encrypt(data)).write(to: url, options: writingOptions)
    }

    private static func contents(of url: URL, _ cipher: any FileCipher) throws -> Data {
        let data = try Data(contentsOf: url)
        guard data.starts(with: header) else { throw LibraryError.notEncrypted }
        return try cipher.decrypt(Data(data.dropFirst(header.count)))
    }

    /// Whether the folder has files that need a key, so a missing key isn't replaced by a new one.
    public static func hasEncryptedFiles(in folder: URL) throws -> Bool {
        try fileNames(in: folder).contains { try isEncrypted(folder.appending(path: $0)) }
    }

    /// One file that opens is enough: a single damaged file mustn't lock the others.
    private static func checkKey(_ folder: URL, _ cipher: any FileCipher) throws {
        var isLocked = false
        for name in try fileNames(in: folder) {
            let url = folder.appending(path: name)
            guard (try? isEncrypted(url)) == true else { continue }
            if (try? contents(of: url, cipher)) != nil { return }
            isLocked = true
        }
        if isLocked { throw LibraryError.wrongKey }
    }

    /// Skips a file that can't be read: it shows up as unreadable later and mustn't lock the others.
    private static func encryptPlainFiles(_ folder: URL, _ cipher: any FileCipher) throws {
        for name in try fileNames(in: folder) {
            let url = folder.appending(path: name)
            guard (try? isEncrypted(url)) == false, let data = try? Data(contentsOf: url) else { continue }
            try write(data, to: url, cipher)
        }
    }

    private static func isEncrypted(_ url: URL) throws -> Bool {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        return try file.read(upToCount: header.count) == header
    }

    /// The paths of the library's own files in a folder. Others, such as the Finder's, are left alone.
    private static func fileNames(in folder: URL) throws -> [String] {
        let path = folder.path(percentEncoded: false)
        guard FileManager.default.fileExists(atPath: path) else { return [] }
        return try FileManager.default.subpathsOfDirectory(atPath: path).filter { ["json", "eml", "jpg"].contains(($0 as NSString).pathExtension) }.sorted()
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
