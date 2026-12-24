import Foundation
import Model

/// What an import added.
public struct LibraryImport: Equatable, Sendable {
    public var added = 0
    /// Cases that were in the library already. They stay as they are.
    public var known = 0
    /// Whether an open case was added whose mailbox isn't connected.
    public var needsMailbox = false

    public init(added: Int = 0, known: Int = 0, needsMailbox: Bool = false) {
        self.added = added
        self.known = known
        self.needsMailbox = needsMailbox
    }
}

extension LibraryStore {
    /// The files of an exported folder, by their path in it.
    public static func exportedFiles(in folder: URL) throws -> [String: Data] {
        var files: [String: Data] = [:]
        for name in try fileNames(in: folder) { files[name] = try Data(contentsOf: folder.appending(path: name)) }
        return files
    }

    /// Adds what an export of everything, or of one case, has and this library lacks.
    ///
    /// - Throws: `LibraryError.notAnExport`, before anything is saved, when the files are something else.
    public func add(_ files: [String: Data]) throws -> LibraryImport {
        func value<Value: Decodable>(_ name: String) throws -> Value? {
            guard let data = files[name] else { return nil }
            do { return try decoder.decode(Value.self, from: data) } catch { throw LibraryError.notAnExport }
        }
        let folders = files.keys.filter { $0.hasSuffix("/case.json") || $0 == "case.json" }.sorted().map { String($0.dropLast("case.json".count)) }
        var found: [(folder: String, item: PrivacyCase)] = []
        for folder in folders { if let item: PrivacyCase = try value("\(folder)case.json") { found.append((folder, item)) } }
        let exported: AppSettings? = try value("settings.json")
        let mailboxes: [MailAccount] = try value("accounts.json") ?? []
        let waiting: [QueueItem] = try value("queue.json") ?? []
        let unclear: [UnclearMail] = try value("unclear.json") ?? []
        guard !found.isEmpty || exported != nil else { throw LibraryError.notAnExport }

        // A mailbox isn't connected by an import, since an export has no passwords. Its ID is kept for when
        // the person connects it.
        let connected = try accounts()
        var settings = try settings()
        if settings.fullName.isEmpty, let exported {
            let former = settings.formerMailboxes
            settings = exported
            settings.formerMailboxes = (exported.formerMailboxes ?? [:]).merging(former ?? [:]) { $1 }
        }
        var ids: [UUID: UUID] = [:]
        for mailbox in mailboxes {
            let address = mailbox.address.lowercased()
            if let id = connected.first(where: { $0.address.lowercased() == address })?.id ?? settings.formerMailboxes?[address] {
                ids[mailbox.id] = id
            } else {
                settings.formerMailboxes = (settings.formerMailboxes ?? [:]).merging([address: mailbox.id]) { $1 }
            }
        }

        var result = LibraryImport()
        for (folder, exported) in found {
            guard try privacyCase(exported.id) == nil else {
                result.known += 1
                continue
            }
            var item = exported
            item.mailboxID = ids[item.mailboxID] ?? item.mailboxID
            if !connected.contains(where: { $0.id == item.mailboxID }) {
                // An export of one case doesn't name its mailbox, but its mails do.
                let senders = Set(item.mails.filter(\.isOutgoing).map { $0.from.lowercased() })
                if let sender = connected.first(where: { senders.contains($0.address.lowercased()) }) { item.mailboxID = sender.id }
                if item.isOpen, !connected.contains(where: { $0.id == item.mailboxID }) { result.needsMailbox = true }
            }
            // It may have gone out after the export, so the person decides whether to send it again.
            for index in item.mails.indices where item.mails[index].delivery == .queued { item.mails[index].delivery = .sending }
            for mail in item.mails {
                if let data = files["\(folder)mail/\(mail.id.uuidString).eml"] { try save(original: data, of: mail.id, in: item.id) }
            }
            for note in item.notes {
                if let data = files["\(folder)photo/\(note.id.uuidString).jpg"] { try save(photo: data, of: note.id, in: item.id) }
            }
            // Last, so an import that was interrupted adds the case again.
            try save(item)
            result.added += 1
        }

        let busy = Set(try cases().cases.filter(\.isOpen).map(\.company.domain))
        try updateQueue { [ids] queue in
            for item in waiting where !busy.contains(item.domain) && !queue.contains(where: { $0.id == item.id || $0.domain == item.domain }) {
                var item = item
                item.mailboxID = item.mailboxID.map { ids[$0] ?? $0 }
                queue.append(item)
            }
        }
        var mails = try unclearMails()
        for mail in unclear where !mails.contains(where: { $0.id == mail.id }) {
            var mail = mail
            mail.mailboxID = ids[mail.mailboxID] ?? mail.mailboxID
            mails.append(mail)
        }
        try save(mails)
        try save(settings)
        return result
    }
}
