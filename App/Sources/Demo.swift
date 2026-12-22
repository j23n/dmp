#if DEBUG
import Engine
import Foundation
import Mail
import Model
import Storage

/// Made-up cases to look around with, without a mailbox: run the app with `-demo`. Nothing is sent.
enum DemoLibrary {
    @MainActor
    static func model() throws -> AppModel {
        let folder = URL.temporaryDirectory.appending(path: "Demo-\(UUID().uuidString)")
        try write(to: folder)
        return try AppModel(folder: folder, isDemo: true)
    }

    private static func write(to folder: URL) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: folder.appending(path: "cases"), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        func save(_ value: some Encodable, _ name: String) throws { try encoder.encode(value).write(to: folder.appending(path: name)) }

        let server = MailAccount.Server(host: "imap.example.org", port: 993, security: .tls, username: "alex@example.org")
        let account = MailAccount(
            address: "alex@example.org", incoming: server, outgoing: server, savesSentMail: true, watchedFolder: "Remove me", lastCheckedAt: .now
        )
        try save([account], "accounts.json")
        try save(AppSettings(fullName: "Alex Example", emails: [account.address], countryCode: "de"), "settings.json")
        try save([
            QueueItem(companyName: "Sample Streaming", domain: "streaming.example", contactEmail: "privacy@streaming.example", source: .passwordExport, accountEmails: [account.address], mark: .erase, addedAt: .now),
            QueueItem(companyName: "Sample Shop", domain: "shop.example", contactEmail: "privacy@shop.example", source: .filedMail, mark: .erase, filedSubject: "20% off this weekend", addedAt: .now),
            QueueItem(companyName: "Small Forum", domain: "forum.example", source: .passwordExport, addedAt: .now),
            QueueItem(companyName: "Sample Bank", domain: "bank.example", contactEmail: "privacy@bank.example", source: .passwordExport, mark: .keep, isSensitive: true, addedAt: .now),
        ], "queue.json")

        func day(_ offset: Double) -> Date { Date(timeIntervalSinceNow: offset * 86400) }
        func add(_ name: String, sent: Double, checked: Double = 0, outcome: CaseOutcome? = nil, _ mails: [(CaseMail.Kind, Double, ReplyKind?, String, String)] = []) throws {
            let domain = "\(name.lowercased().replacingOccurrences(of: " ", with: "-")).example"
            let contact = "privacy@\(domain)"
            var item = PrivacyCase(
                reference: CaseReference.make(), company: .init(name: name, domain: domain, email: contact), right: .erasure, language: .english,
                requester: .init(fullName: "Alex Example", accountEmails: [account.address]), mailboxID: account.id, createdAt: day(sent),
                outcome: outcome, lastCheckedAt: day(checked)
            )
            let request: (CaseMail.Kind, Double, ReplyKind?, String, String) = (.request, sent, nil, "Request for erasure under Article 17 GDPR [\(item.reference)]", "Dear Sir or Madam,\n\nI request that you erase all personal data concerning me.")
            try manager.createDirectory(at: folder.appending(path: "cases/\(item.id.uuidString)/mail"), withIntermediateDirectories: true)
            for (kind, offset, label, subject, body) in [request] + mails {
                let isReply = kind == .reply
                let from = isReply ? contact : account.address, to = isReply ? account.address : contact
                let outgoing = OutgoingMail(from: .init(address: from), to: to, subject: subject, body: body, messageID: OutgoingMail.newMessageID(for: from), date: day(offset))
                let mail = CaseMail(
                    kind: kind, delivery: isReply ? .received : .sent, messageID: outgoing.messageID, from: from, to: to, subject: subject,
                    date: day(offset), replyKind: label, labeledBy: label == nil ? nil : .model, handledAt: outcome == nil ? nil : day(offset)
                )
                try outgoing.data().write(to: folder.appending(path: "cases/\(item.id.uuidString)/mail/\(mail.id.uuidString).eml"))
                item.mails.append(mail)
            }
            try save(item, "cases/\(item.id.uuidString)/case.json")
        }
        try add("Sample Travel", sent: -9, [(.reply, -7, .asksForIdentity, "Re: Your request", "Hello,\n\nplease send us a copy of your ID card so that we can process your request.\n\nSample Travel")])
        try add("Sample Fitness", sent: -40)
        try add("Sample Social", sent: -4, [(.reply, -4, .acknowledgement, "We got your message", "This is an automatic reply.")])
        try add("Sample Tickets", sent: -30, outcome: .init(kind: .erased, date: day(-12)), [(.reply, -12, .confirmed, "Your data was erased", "We erased your account and all data in it.")])
    }
}

struct DemoConnector: MailConnector, Outbox {
    func verify() async throws {}
    func folders() async throws -> [MailFolder] { [MailFolder(name: "INBOX"), MailFolder(name: "Remove me")] }
    func createFolder(_ name: String) async throws {}
    func findMail(for watches: [CaseWatch], cursors: [String: FolderCursor]) async throws -> (mails: [FoundMail], cursors: [String: FolderCursor]) { ([], cursors) }
    func filedMail(in folder: String, after cursor: FolderCursor?) async throws -> (mails: [Data], cursor: FolderCursor) { ([], .init(validity: 1, next: 1)) }
    func file(messageIDs: Set<String>, into folder: String) async throws {}
    func openOutbox() async throws -> any Outbox { self }
    func send(_ message: Data, from sender: String, to recipient: String, date: Date, willTransmit: @escaping @Sendable () async throws -> Void) async throws { try await willTransmit() }
    func close() async {}
}
#endif
