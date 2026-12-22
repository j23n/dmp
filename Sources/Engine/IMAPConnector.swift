import Foundation
import Mail
import Model

/// Reaches a mailbox over IMAP and SMTP.
public struct IMAPConnector: MailConnector {
    let account: MailAccount
    let password: String
    let opener: any ByteStreamOpener

    public init(account: MailAccount, password: String, opener: any ByteStreamOpener) {
        self.account = account
        self.password = password
        self.opener = opener
    }

    public func verify() async throws {
        try await withClient { _ in }
        let outbox = try await openOutbox()
        await outbox.close()
    }

    public func folders() async throws -> [MailFolder] {
        try await withClient { try await $0.folders() }
    }

    public func folder(named name: String) async throws -> String {
        try await withClient { try await $0.folder(named: name) }
    }

    // MARK: Finding mail

    /// The folders replies can be in. Where one folder holds all mail, that one, spam and trash cover
    /// everything.
    static func searchable(_ folders: [MailFolder]) -> [MailFolder] {
        let readable = folders.filter(\.isSelectable)
        if let all = readable.first(where: { $0.role == .all }) {
            return [all] + readable.filter { $0.role == .junk || $0.role == .trash }
        }
        return readable.filter { $0.role != .sent && $0.role != .drafts }
    }

    public func findMail(for watches: [CaseWatch], cursors: [String: FolderCursor]) async throws -> (mails: [FoundMail], cursors: [String: FolderCursor]) {
        guard !watches.isEmpty else { return ([], cursors) }
        return try await withClient { client in
            var found: [String: FoundMail] = [:]
            var newCursors: [String: FolderCursor] = [:]
            for folder in Self.searchable(try await client.folders()) {
                let status: FolderStatus
                do {
                    status = try await client.examine(folder.name)
                } catch MailError.noSuchFolder {
                    // Some servers list folders that can't be opened.
                    continue
                }
                let cursor = cursors[folder.name].flatMap { $0.validity == status.validity ? $0 : nil }
                newCursors[folder.name] = FolderCursor(validity: status.validity, next: status.next)
                if status.count == 0 || (cursor != nil && status.next != 0 && cursor?.next == status.next) { continue }

                var numbers: Set<UInt32> = []
                // A handful of cases per search keeps the command short enough for any server.
                for start in stride(from: 0, to: watches.count, by: 5) {
                    let group = Array(watches[start..<min(start + 5, watches.count)])
                    numbers.formUnion(try await client.search(Self.criteria(for: group, from: cursor?.next)))
                }
                let hits = numbers.filter { $0 >= cursor?.next ?? 0 }.sorted()
                let headers = try await client.headers(of: hits)
                for number in hits {
                    guard let header = headers[number] else { continue }
                    let message = MIMEMessage(header)
                    // Only mail that belongs to a case is read further than its headers.
                    guard ReplyMatcher.isCandidate(message, for: watches) else { continue }
                    let id = ReplyMatcher.identifier(of: message)
                    let isSpam = folder.role == .junk
                    if let known = found[id] {
                        found[id]?.isSpam = known.isSpam && isSpam
                    } else if let data = try await client.message(number) {
                        found[id] = FoundMail(data: data, isSpam: isSpam)
                    }
                }
            }
            return (found.sorted { $0.key < $1.key }.map(\.value), newCursors)
        }
    }

    /// The server does the looking, so the app never goes through the rest of the mailbox.
    static func criteria(for watches: [CaseWatch], from number: UInt32?) -> SearchCriteria {
        var alternatives: [SearchCriteria] = []
        for watch in watches {
            alternatives += watch.domains.sorted().map { .from($0) }
            alternatives.append(.subject(watch.reference))
            for id in watch.sentMessageIDs.sorted() {
                alternatives += [.header("In-Reply-To", id), .header("References", id)]
            }
            for recipient in watch.recipients.sorted() {
                alternatives.append(.and([.any([.from("mailer-daemon"), .from("postmaster")]), .text(recipient)]))
            }
        }
        // Servers compare days in their own time zone, so the search starts a day early.
        let since = (watches.map(\.since).min() ?? .distantPast).addingTimeInterval(-86400)
        // A folder with all mail also holds drafts.
        var all: [SearchCriteria] = [.since(since), .notDraft, .any(alternatives)]
        if let number { all.insert(.numbered(from: number), at: 0) }
        return .and(all)
    }

    public func filedMail(in folder: String, after cursor: FolderCursor?) async throws -> (mails: [Data], cursor: FolderCursor) {
        try await withClient { client in
            let status = try await client.examine(folder)
            let start = cursor.flatMap { $0.validity == status.validity ? $0.next : nil } ?? 1
            let new = FolderCursor(validity: status.validity, next: max(status.next, start))
            guard status.count > 0, status.next == 0 || status.next > start else { return ([], new) }
            let numbers = try await client.search(.numbered(from: start)).filter { $0 >= start }
            let headers = try await client.headers(of: numbers)
            var mails: [Data] = []
            for number in numbers {
                guard let header = headers[number] else { continue }
                // Only a mail the person forwarded to themselves has the company in its text.
                let isForwarded = MIMEMessage(header).from?.address.lowercased() == account.address.lowercased()
                mails.append(isForwarded ? try await client.message(number) ?? header : header)
            }
            let next = max(new.next, (numbers.last ?? 0) + 1)
            return (mails, FolderCursor(validity: status.validity, next: next))
        }
    }

    public func file(messageIDs: Set<String>, into folder: String) async throws {
        try await withClient { client in
            try await client.move(messageIDs: messageIDs, from: "INBOX", to: try await client.folder(named: folder))
        }
    }

    // MARK: Connections

    private func withClient<Result: Sendable>(_ body: @Sendable (IMAPClient) async throws -> Result) async throws -> Result {
        let client = try await signedInClient()
        do {
            let result = try await body(client)
            await client.signOut()
            return result
        } catch {
            await client.signOut()
            throw error
        }
    }

    func signedInClient() async throws -> IMAPClient {
        let server = account.incoming
        do {
            return try await client(username: server.username)
        } catch MailError.signInRefused(let reason) {
            // iCloud wants the name before the @ for some accounts and the whole address for others.
            guard server.host == "imap.mail.me.com", let name = server.username.split(separator: "@").first,
                  name.count < server.username.count else { throw MailError.signInRefused(reason) }
            return try await client(username: String(name))
        }
    }

    private func client(username: String) async throws -> IMAPClient {
        let server = account.incoming
        let stream = try await opener.open(host: server.host, port: server.port, security: server.security == .tls ? .tls : .startTLS(.imap))
        let client = IMAPClient(stream: stream)
        do {
            try await client.signIn(username: username, password: password, expectsGreeting: server.security == .tls)
        } catch {
            await stream.close()
            throw error
        }
        return client
    }

    public func openOutbox() async throws -> any Outbox {
        let server = account.outgoing
        let stream = try await opener.open(host: server.host, port: server.port, security: server.security == .tls ? .tls : .startTLS(.smtp))
        let client = SMTPClient(stream: stream)
        do {
            try await client.signIn(username: server.username, password: password, expectsGreeting: server.security == .tls)
        } catch {
            await stream.close()
            throw error
        }
        return SMTPOutbox(client: client, connector: self)
    }
}

/// Sends mails one after the other and files a copy of each where the provider doesn't do that itself.
struct SMTPOutbox: Outbox {
    let client: SMTPClient
    let connector: IMAPConnector

    func send(_ message: Data, from sender: String, to recipient: String, date: Date, willTransmit: @escaping @Sendable () async throws -> Void) async throws {
        do {
            try await client.send(message, from: sender, to: recipient, willTransmit: willTransmit)
        } catch {
            await client.reset()
            throw error
        }
        guard !connector.account.savesSentMail else { return }
        // The mail is out. A missing copy in the Sent folder doesn't change that, and the case has its
        // own.
        guard let imap = try? await connector.signedInClient() else { return }
        if let folders = try? await imap.folders(), let sent = folders.first(where: { $0.role == .sent }) ?? folders.first(where: Self.looksLikeSent) {
            // Some servers have filed it themselves by now.
            let id = MIMEMessage(message).messageID
            _ = try? await imap.examine(sent.name)
            let filed = if let id { (try? await imap.search(.header("Message-ID", id))) ?? [] } else { [UInt32]() }
            if filed.isEmpty { try? await imap.append(message, to: sent.name, date: date) }
        }
        await imap.signOut()
    }

    /// For a server that doesn't say what its folders are for.
    private static func looksLikeSent(_ folder: MailFolder) -> Bool {
        let last = folder.name.components(separatedBy: folder.delimiter ?? "/").last ?? folder.name
        return ["sent", "sent messages", "sent items", "gesendet", "gesendete objekte", "gesendete elemente"].contains(last.lowercased())
    }

    func close() async { await client.signOut() }
}
