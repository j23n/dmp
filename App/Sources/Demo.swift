#if DEBUG
import Directory
import Engine
import Foundation
import Letters
import Mail
import Model
import Storage

/// Made-up cases to look around with, without a mailbox: run the app with `-demo`. Nothing is sent. They are
/// written as plain files, which the library encrypts when it opens them.
enum DemoLibrary {
    /// How far the person is.
    enum Moment {
        /// The companies are sorted, and the first requests are ready.
        case firstRequests
        /// A week later, when the first answers are in.
        case firstAnswers
        /// Months later: silent companies, and mail that went wrong.
        case deadlines
        /// The mailbox isn't connected yet.
        case start
    }

    @MainActor
    static func model(_ moment: Moment = .firstAnswers) throws -> AppModel {
        let folder = URL.temporaryDirectory.appending(path: "Demo-\(UUID().uuidString)")
        try DemoWriter(folder: folder).write(moment)
        return try AppModel(folder: folder, cipher: LibraryCipher(), isDemo: true)
    }

    /// What the search on a company's website finds.
    static func contacts(for domain: String) -> [PrivacyContactFinder.Contact] {
        guard let page = URL(string: "https://\(domain)/privacy") else { return [] }
        return ["privacy", "info"].map { .init(email: "\($0)@\(domain)", page: page) }
    }
}

private struct DemoWriter {
    let folder: URL
    private let encoder = JSONEncoder()
    private let account = {
        let server = MailAccount.Server(host: "imap.example.org", port: 993, security: .tls, username: "alex@example.org")
        return MailAccount(address: "alex@example.org", incoming: server, outgoing: server, savesSentMail: true, watchedFolder: "Remove me", lastCheckedAt: Date(timeIntervalSinceNow: -120))
    }()

    init(folder: URL) {
        self.folder = folder
        encoder.dateEncodingStrategy = .iso8601
    }

    private func save(_ value: some Encodable, _ name: String) throws {
        try encoder.encode(value).write(to: folder.appending(path: name))
    }

    private func day(_ offset: Double) -> Date { Date(timeIntervalSinceNow: offset * 86400) }

    func write(_ moment: DemoLibrary.Moment) throws {
        try FileManager.default.createDirectory(at: folder.appending(path: "cases"), withIntermediateDirectories: true)
        guard moment != .start else { return }
        try save([account], "accounts.json")
        try save(
            AppSettings(fullName: "Alex Example", emails: [account.address], countryCode: "de", labelsRepliesOnDevice: true, authorityID: Authority.germanStates["BE"], sendsNotifications: true),
            "settings.json"
        )
        switch moment {
        case .start: break
        case .firstRequests: try save(ready + others, "queue.json")
        case .firstAnswers:
            try save(others, "queue.json")
            try writeFirstAnswers()
        case .deadlines:
            try save(others, "queue.json")
            try save([UnclearMail(subject: "Your parcel is on its way", deliveredTo: account.address, mailboxID: account.id)], "unclear.json")
            try writeDeadlines()
        }
    }

    // MARK: Queue

    private func company(
        _ name: String, _ address: String? = nil, mark: QueueItem.Mark = .undecided, language: LetterLanguage = .english,
        contact: String? = "privacy", source: QueueItem.Source = .passwordExport, isSensitive: Bool = false, subject: String? = nil
    ) -> QueueItem {
        let domain = "\(name.lowercased()).example"
        return QueueItem(
            companyName: name, domain: domain, contactEmail: contact.map { "\($0)@\(domain)" }, source: source, accountEmails: [address ?? account.address],
            deliveredTo: subject == nil ? nil : address, mailboxID: subject == nil ? nil : account.id, language: language, mark: mark,
            isSensitive: isSensitive, filedSubject: subject, addedAt: .now
        )
    }

    private var ready: [QueueItem] {
        [
            company("Kaufnest", "kaufnest@alex.example", mark: .erase, language: .german, source: .filedMail, subject: "Last chance: 20% off everything"),
            company("Tripvella", "alex+trips@example.org", mark: .erase),
            company("Gymnari", "gym@alex.example", mark: .erase),
            company("Streamhollow", "streaming@alex.example", mark: .erase),
            company("Ticketlark", mark: .erase),
            company("Pixelkeep", mark: .access),
            company("Forumwald", "forum@alex.example", mark: .erase, language: .german, contact: nil),
        ]
    }

    private var others: [QueueItem] {
        [
            company("Rezeptico", "rezepte@alex.example", language: .german), company("Ridehop"), company("Kleinmarkt", language: .german),
            company("Bahnfuchs", language: .german), company("Buchlaube", language: .german, contact: nil), company("Fotofant"),
            company("Laufladen", "shoes@alex.example"), company("Musikmolch"), company("Reisekauz", contact: nil), company("Spielwiesel"),
            company("Teetassel", language: .german), company("Zettelwerk"),
            company("Musterbank", mark: .keep, language: .german, isSensitive: true), company("Schirmkasse", mark: .keep, language: .german, isSensitive: true),
            company("Posteule", mark: .keep, isSensitive: true),
        ]
    }

    // MARK: Cases

    /// A mail of a case after its request.
    private struct Step {
        var kind = CaseMail.Kind.reply
        var day: Double
        var delivery: CaseMail.Delivery?
        var from: String?
        var label: ReplyKind?
        var labeler = CaseMail.Labeler.model
        var subject: String?
        var text = ""
        var quote: String?
        var highlight: String?
        var isUncertain = false
        var attachment: String?
    }

    private func write(
        _ name: String, _ alias: String? = nil, reference: String, right: PrivacyRight = .erasure, sent: Double, delivery: CaseMail.Delivery = .sent,
        failure: String? = nil, outcome: CaseOutcome? = nil, _ steps: [Step] = []
    ) throws {
        let domain = "\(name.lowercased()).example", contact = "privacy@\(domain)", address = alias ?? account.address
        var item = PrivacyCase(
            reference: reference, company: .init(name: name, domain: domain, email: contact), right: right, language: .english,
            requester: .init(fullName: "Alex Example", accountEmails: [address]), mailboxID: account.id, senderAddress: alias,
            createdAt: day(sent), outcome: outcome, lastCheckedAt: .now
        )
        let mailFolder = folder.appending(path: "cases/\(item.id.uuidString)/mail")
        try FileManager.default.createDirectory(at: mailFolder, withIntermediateDirectories: true)
        let writer = LetterWriter(), rules = DeadlineRules(), request = writer.request(for: item)

        for step in [Step(kind: .request, day: sent, delivery: delivery)] + steps {
            let isOutgoing = step.kind != .reply && step.kind != .bounce
            let letter = switch step.kind {
            case .request: request
            case .reminder: writer.reminder(for: item, rules: rules, now: day(step.day))
            case .finalNotice: writer.finalNotice(for: item, rules: rules, now: day(step.day))
            default: Letter(subject: step.subject ?? "Re: \(request.subject)", body: step.text)
            }
            let from = isOutgoing ? address : step.from ?? contact, to = isOutgoing ? contact : address
            let outgoing = OutgoingMail(
                from: .init(address: from), to: to, subject: letter.subject, body: letter.body, messageID: OutgoingMail.newMessageID(for: from), date: day(step.day)
            )
            var mail = CaseMail(
                kind: step.kind, delivery: isOutgoing ? step.delivery ?? .sent : .received, messageID: outgoing.messageID,
                inReplyTo: step.kind == .bounce ? item.mails.first?.messageID : nil, from: from, to: to, subject: letter.subject, date: day(step.day),
                needsConfirmation: step.isUncertain, replyKind: step.label, labeledBy: step.label == nil ? nil : step.labeler,
                quote: step.quote, highlight: step.highlight, handledAt: outcome == nil ? nil : day(step.day)
            )
            if mail.delivery == .failed { mail.failure = failure }
            let original = try step.attachment.map { Self.mail(outgoing, with: $0) } ?? outgoing.data()
            try original.write(to: mailFolder.appending(path: "\(mail.id.uuidString).eml"))
            item.mails.append(mail)
        }
        try save(item, "cases/\(item.id.uuidString)/case.json")
    }

    /// The mail with a small file attached.
    private static func mail(_ mail: OutgoingMail, with name: String) -> Data {
        let file = Data("Made-up data.".utf8).base64EncodedString()
        return Data("""
        From: \(mail.from.address)\r
        To: \(mail.to)\r
        Subject: \(mail.subject)\r
        Message-ID: <\(mail.messageID)>\r
        MIME-Version: 1.0\r
        Content-Type: multipart/mixed; boundary="part"\r
        \r
        --part\r
        Content-Type: text/plain; charset=utf-8\r
        \r
        \(mail.body)\r
        --part\r
        Content-Type: application/zip; name="\(name)"\r
        Content-Disposition: attachment; filename="\(name)"\r
        Content-Transfer-Encoding: base64\r
        \r
        \(file)\r
        --part--\r

        """.utf8)
    }

    private func writeFirstAnswers() throws {
        // A minute apart, which keeps their order.
        try write("Tripvella", "alex+trips@example.org", reference: "PR-7KM4XQD", sent: -7, [
            Step(
                day: -5, label: .asksForIdentity,
                text: "Hello Alex,\n\nplease send us a copy of your ID card, front and back, so that we can process your request.\n\nTripvella Customer Care",
                quote: "please send us a copy of your ID card, front and back, so that we can process your request.", highlight: "a copy of your ID card, front and back"
            ),
        ])
        try write("Forumwald", "forum@alex.example", reference: "PR-6NBQ2TW", sent: -6.999, [
            Step(
                day: -2, label: .asksToConfirm, subject: "Please confirm your request",
                text: "Hello Alex,\n\nplease confirm your email address, so that we can process your request:\nhttps://forumwald.example/confirm\n\nForumwald Team",
                quote: "please confirm your email address, so that we can process your request", highlight: "confirm your email address"
            ),
        ])
        try write("Kaufnest", "kaufnest@alex.example", reference: "PR-4HTX8ZN", sent: -6.998, [
            Step(
                day: -1, label: .confirmed, subject: "Your data has been deleted",
                text: "Hello Alex,\n\nwe have deleted your customer account and all personal data. Invoices are kept until 31 December 2034 as tax law requires.\n\nKaufnest Data Protection",
                quote: "we have deleted your customer account and all personal data. Invoices are kept until 31 December 2034 as tax law requires.",
                highlight: "we have deleted your customer account and all personal data."
            ),
        ])
        try write("Ticketlark", reference: "PR-9HWD2FM", sent: -6.997, [
            Step(
                day: -2, label: .refuses, subject: "Your request for erasure",
                text: "Dear customer,\n\nwe erased your account and newsletter data. We have to keep your order history due to legal obligations.\n\nTicketlark",
                quote: "We have to keep your order history due to legal obligations.", highlight: "due to legal obligations"
            ),
        ])
        try write("Streamhollow", "streaming@alex.example", reference: "PR-3CZR7VK", sent: -6.996, [
            Step(
                day: -3, label: .announcesExtension,
                text: "Hello,\n\ndue to a high number of requests we will need two more months to answer you.\n\nStreamhollow",
                quote: "due to a high number of requests we will need two more months to answer you.", highlight: "two more months"
            ),
        ])
        try write("Gymnari", "gym@alex.example", reference: "PR-9TRW3HB", sent: -6.995, [
            Step(
                day: -6.99, from: "no-reply@gymnari.example", label: .acknowledgement, labeler: .rule, subject: "We got your message",
                text: "Hello,\n\nthank you for contacting Gymnari. This is an automatic reply. We will get back to you as soon as we can.\n\nYour Gymnari team"
            ),
        ])
        try write("Pixelkeep", reference: "PR-5VGK9DX", right: .access, sent: -6.994)
    }

    private func writeDeadlines() throws {
        try write("Gymnari", "gym@alex.example", reference: "PR-9TRW3HB", sent: -36, [
            Step(day: -36, from: "no-reply@gymnari.example", label: .acknowledgement, labeler: .rule, subject: "We got your message", text: "This is an automatic reply."),
        ])
        try write("Streamhollow", "streaming@alex.example", reference: "PR-3CZR7VK", sent: -55, [Step(kind: .reminder, day: -20)])
        try write("Ridehop", reference: "PR-8XDM4LC", sent: -80, [Step(kind: .reminder, day: -45), Step(kind: .finalNotice, day: -20)])
        try write(
            "Kaufnest", "kaufnest@alex.example", reference: "PR-4HTX8ZN", sent: 0, delivery: .failed, failure: "553 5.7.1 Sender address rejected: not owned by user"
        )
        try write("Ticketlark", reference: "PR-9HWD2FM", sent: 0, delivery: .sending)
        try write("Pixelkeep", reference: "PR-5VGK9DX", right: .access, sent: -7, [
            Step(
                day: -1, from: "support@mail.pixelkeep.example", subject: "Ticket 48213 has been updated", text: "Hi Alex,\n\nyour data export is being prepared.",
                quote: "your data export is being prepared.", isUncertain: true
            ),
        ])
        try write("Fotofant", reference: "PR-2WLN6HG", right: .access, sent: -23, [
            Step(day: -1, label: .confirmed, subject: "Your data", text: "Hello Alex,\n\nattached is a copy of your data.\n\nFotofant", attachment: "fotofant-export.zip"),
        ])
        try write("Musikmolch", reference: "PR-7QTB3RZ", sent: -9, [
            Step(day: -4, subject: "Your message", text: "Hello Alex,\n\nwe forwarded your message to the right team.\n\nMusikmolch"),
        ])
        try write("Rezeptico", "rezepte@alex.example", reference: "PR-5LFX8WC", sent: -3, [
            Step(kind: .bounce, day: -3, from: "mailer-daemon@example.org", subject: "Undelivered Mail Returned to Sender", text: "The address privacy@rezeptico.example doesn’t exist."),
        ])
        try write("Tripvella", "alex+trips@example.org", reference: "PR-7KM4XQD", sent: -34, outcome: .init(kind: .erased, date: day(-20)), [
            Step(day: -20, label: .confirmed, subject: "Your data has been erased", text: "Hello Alex,\n\nwe erased your account and all data in it.\n\nTripvella"),
        ])
        try write("Laufladen", "shoes@alex.example", reference: "PR-6KVP9XT", sent: -40, outcome: .init(kind: .refusalAccepted, date: day(-15)), [
            Step(day: -15, label: .refuses, subject: "Your request", text: "Hello Alex,\n\nwe erased everything except your invoices, which tax law makes us keep until 2034.\n\nLaufladen"),
        ])
        try write("Reisekauz", reference: "PR-4DGC8MN", sent: -120, outcome: .init(kind: .complaintFiled, date: day(-30)))
    }
}

struct DemoConnector: MailConnector, Outbox {
    func verify() async throws {}
    func folders() async throws -> [MailFolder] { [MailFolder(name: "INBOX"), MailFolder(name: "Remove me")] }
    func folder(named name: String) async throws -> String { name }
    func findMail(for watches: [CaseWatch], cursors: [String: FolderCursor]) async throws -> (mails: [FoundMail], cursors: [String: FolderCursor]) { ([], cursors) }
    func filedMail(in folder: String, after cursor: FolderCursor?) async throws -> (mails: [Data], cursor: FolderCursor) { ([], .init(validity: 1, next: 1)) }
    func file(messageIDs: Set<String>, into folder: String) async throws {}
    func openOutbox() async throws -> any Outbox { self }
    func send(_ message: Data, from sender: String, to recipient: String, date: Date, willTransmit: @escaping @Sendable () async throws -> Void) async throws { try await willTransmit() }
    func close() async {}
}
#endif
