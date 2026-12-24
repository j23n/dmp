import Directory
@testable import Engine
import Foundation
import Mail
import Model
import Storage
import Testing

private let imapPort = ProcessInfo.processInfo.environment["MAIL_TEST_IMAP_PORT"].flatMap(Int.init)
private let smtpPort = ProcessInfo.processInfo.environment["MAIL_TEST_SMTP_PORT"].flatMap(Int.init)

/// What these tests save doesn't need encryption.
private struct NoCipher: FileCipher {
    func encrypt(_ data: Data) -> Data { data }
    func decrypt(_ data: Data) -> Data { data }
}

/// The app's way from the queue to the closed case, against a real IMAP server
/// (tools/mail-server/run.sh). They share one mailbox, so they run one after the other.
@Suite(.serialized, .enabled(if: imapPort != nil && smtpPort != nil, "needs tools/mail-server/run.sh"))
struct WholeFlowTests {
    static let address = "ada@me.test.org"
    let store: LibraryStore
    let account: MailAccount
    let connector: IMAPConnector

    init() async throws {
        store = try LibraryStore(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), cipher: NoCipher())
        account = MailAccount(
            address: Self.address,
            incoming: .init(host: "localhost", port: imapPort!, security: .tls, username: Self.address),
            outgoing: .init(host: "localhost", port: smtpPort!, security: .tls, username: Self.address),
            savesSentMail: false
        )
        connector = IMAPConnector(account: account, password: "pässword", opener: PlainOpener())
        try await store.save([account])
        try await store.save(AppSettings(fullName: "Ada Lövelace", emails: [Self.address]))
    }

    var center: RequestCenter {
        RequestCenter(store: store, pause: .zero) { IMAPConnector(account: $0, password: "pässword", opener: PlainOpener()) }
    }

    /// The mailbox, for doing what the person or a company does.
    func mailbox(_ user: String = address) async throws -> IMAPClient {
        let client = IMAPClient(stream: try PlainSocket(port: imapPort!))
        try await client.signIn(username: user, password: "pässword")
        return client
    }

    func put(_ raw: String, in folder: String, flags: String = "()") async throws {
        let client = try await mailbox()
        try await client.append(Data(raw.replacingOccurrences(of: "\n", with: "\r\n").utf8), to: folder, date: .now, flags: flags)
        await client.signOut()
    }

    func messageIDs(in folder: String) async throws -> Set<String> {
        let client = try await mailbox()
        _ = try await client.examine(folder)
        let headers = try await client.headers(of: client.search(.all))
        await client.signOut()
        return Set(headers.values.compactMap { MIMEMessage($0).messageID })
    }

    /// Sends a request to a made-up company of its own, so tests don't find each other's mail.
    func sendRequest(contact: String = "privacy", to center: RequestCenter) async throws -> PrivacyCase {
        let domain = "\(UUID().uuidString.prefix(8).lowercased())-shop.org"
        let item = QueueItem(companyName: "Shop", domain: domain, contactEmail: "\(contact)@\(domain)", source: .manual, mark: .erase, addedAt: .now)
        try await center.enqueue([item])
        try await center.approve(try await center.prepare([item.id]))
        #expect(try await center.sendQueued().isEmpty)
        return try #require(try await store.cases().cases.first { $0.company.domain == domain })
    }

    @Test func signsIn() async throws {
        try await connector.verify()
        await #expect(throws: MailError.self) {
            try await IMAPConnector(account: account, password: "wrong", opener: PlainOpener()).verify()
        }
        #expect(try await connector.folders().contains { $0.role == .trash })
    }

    @Test func requestReplyAnswerAndClose() async throws {
        let center = center
        let item = try await sendRequest(to: center)
        let id = item.mails[0].messageID
        #expect(try await messageIDs(in: "Sent").contains(id))

        // The company got exactly what the case keeps.
        let company = try await mailbox("company")
        _ = try await company.examine("INBOX")
        let received = try await company.message(#require(try await company.search(.header("Message-ID", id)).first))
        #expect(received == (await store.original(of: item.mails[0].id, in: item.id)))
        await company.signOut()

        // One reply the person archived, one in a new thread that went to spam, one they deleted.
        let person = try await mailbox()
        if try await !person.folders().contains(where: { $0.name == "Archiv/Früher" }) { try await person.createFolder("Archiv/Früher") }
        await person.signOut()
        let sender = "From: Shop <team@\(item.company.domain)>\nTo: \(Self.address)\n"
        try await put("\(sender)Message-ID: <a-\(id)>\nIn-Reply-To: <\(id)>\nAuto-Submitted: auto-replied\nSubject: Re: Request\n\nWe got it.", in: "Archiv/Früher")
        try await put("From: desk@tickets.test.org\nMessage-ID: <b-\(id)>\nSubject: [Ticket] \(item.reference)\n\nYour ID please.", in: "Junk")
        try await put("\(sender)Message-ID: <c-\(id)>\nReferences: <x@y> <\(id)>\nSubject: Re: Request\n\nErased.", in: "Trash")
        // Not about the case: a newsletter, and mail from someone else.
        try await put("\(sender)Message-ID: <d-\(id)>\nList-Unsubscribe: <x>\nSubject: Offers\n\nBuy.", in: "INBOX")
        try await put("From: bob@friends.test.org\nMessage-ID: <e-\(id)>\nSubject: Lunch\n\nToday?", in: "INBOX")

        // Written by the person in a mail program: sent, and still a draft.
        try await put("From: \(Self.address)\nMessage-ID: <f-\(id)>\nIn-Reply-To: <\(id)>\nSubject: Re: Request\n\nI already did.", in: "INBOX")
        try await put("\(sender)Message-ID: <g-\(id)>\nIn-Reply-To: <\(id)>\nSubject: Re: Request\n\nWe need", in: "INBOX", flags: "(\\Draft)")

        #expect(try await center.check().updatedCases == [item.id])
        let found = try #require(try await store.privacyCase(item.id))
        #expect(Set(found.mails.map(\.messageID)) == [id, "a-\(id)", "b-\(id)", "c-\(id)"])
        #expect(found.mails.first { $0.messageID == "a-\(id)" }?.replyKind == .acknowledgement)
        #expect(found.mails.first { $0.messageID == "b-\(id)" }?.foundInSpam == true)
        #expect(!found.mails.contains { $0.needsConfirmation })
        // Nothing new: the next check reads nothing twice.
        #expect(try await center.check().updatedCases.isEmpty)
        #expect(try await center.check(thorough: true).updatedCases.isEmpty)
        // And it left the mailbox alone.
        #expect(try await messageIDs(in: "Trash").contains("c-\(id)"))

        let ticket = try #require(found.mails.first { $0.messageID == "b-\(id)" })
        try await center.label(ticket.id, in: item.id, as: .asksForIdentity)
        try await center.approve(try await center.draft(.answer, for: item.id, answering: ticket.id), for: item.id)
        try await center.sendQueued()
        let answer = try #require(try await store.privacyCase(item.id)?.mails.last { $0.kind == .answer })
        #expect(answer.delivery == .sent && answer.to == "desk@tickets.test.org" && answer.inReplyTo == "b-\(id)")
    }

    @Test func aBounceIsTiedToItsRequest() async throws {
        let center = center
        let item = try await sendRequest(contact: "bounce", to: center)
        try await center.check()
        let bounce = try #require(try await store.privacyCase(item.id)?.mails.last)
        #expect(bounce.kind == .bounce && bounce.inReplyTo == item.mails[0].messageID)
    }

    @Test func aRefusalAndACutConnection() async throws {
        let refused = try await sendRequest(contact: "refuse", to: center)
        #expect(refused.mails[0].delivery == .failed && refused.mails[0].failure?.contains("no such user") == true)

        let domain = "\(UUID().uuidString.prefix(8).lowercased())-shop.org"
        let item = QueueItem(companyName: "Cut", domain: domain, contactEmail: "cut@\(domain)", source: .manual, mark: .erase, addedAt: .now)
        let center = center
        try await center.enqueue([item])
        try await center.approve(try await center.prepare([item.id]))
        #expect(try await center.sendQueued()[Self.address] == .disconnected)
        #expect(try await store.cases().cases.first { $0.company.domain == domain }?.mails[0].delivery == .sending)
    }

    /// Some servers put a copy of what they send into the Sent folder themselves.
    @Test func keepsOneCopyInTheSentFolder() async throws {
        let id = OutgoingMail.newMessageID(for: Self.address)
        try await put("From: \(Self.address)\nMessage-ID: <\(id)>\nSubject: Filed by the server\n\nHi", in: "Sent")
        let mail = OutgoingMail(from: .init(address: Self.address), to: "privacy@example.org", subject: "Filed by the server", body: "Hi", messageID: id, date: .now)
        let outbox = try await connector.openOutbox()
        try await outbox.send(try mail.data(), from: Self.address, to: "privacy@example.org", date: .now) {}
        await outbox.close()

        let client = try await mailbox()
        _ = try await client.examine("Sent")
        #expect(try await client.search(.header("Message-ID", id)).count == 1)
        await client.signOut()
    }

    @Test func theWatchedFolderFillsTheQueue() async throws {
        let folder = "Löschen \(UUID().uuidString.prefix(6))"
        let center = center
        #expect(try await connector.folder(named: folder) == folder)
        try await store.updateAccount(account.id) { $0.watchedFolder = folder }
        #expect(try await center.check().newQueueItems == 0)

        try await put("From: Spotify <no-reply@news.spotify.com>\nTo: \(Self.address)\nMessage-ID: <\(UUID())@x>\nSubject: Your week\n\nHi", in: folder)
        try await put("From: Ada <\(Self.address)>\nTo: \(Self.address)\nMessage-ID: <\(UUID())@x>\nSubject: Fwd: Hi\n\n--- Forwarded ---\nFrom: Netflix <info@netflix.com>\n\nHi", in: folder)
        try await put("From: bob@gmail.com\nMessage-ID: <\(UUID())@x>\nSubject: Lunch\n\nHi", in: folder)
        let report = try await center.check()
        #expect(report.newQueueItems == 2 && report.unclearFiledMails.map(\.subject) == ["Lunch"])
        #expect(try await store.unclearMails() == report.unclearFiledMails)
        #expect(Set(try await store.queue().compactMap(\.directoryID)) == ["spotify", "netflix"])
        #expect(try await store.queue().allSatisfy { $0.mark == .erase })
        #expect(try await store.queue().first { $0.directoryID == "spotify" }?.mailboxID == account.id)
        // Only new mail counts next time, so a company the person took out stays out.
        try await store.save([QueueItem]())
        #expect(try await center.check().newQueueItems == 0)
    }

    @Test func filingMovesOnlyRequestMailAndOnlyWhenAsked() async throws {
        let center = center
        let item = try await sendRequest(to: center)
        let id = item.mails[0].messageID
        let sender = "From: Shop <team@\(item.company.domain)>\n"
        try await put("\(sender)Message-ID: <a-\(id)>\nIn-Reply-To: <\(id)>\nSubject: Re: Request\n\nHi", in: "INBOX")
        try await center.check()
        #expect(try await messageIDs(in: "INBOX").contains("a-\(id)"))

        try await store.updateAccount(account.id) { $0.filingFolder = "Privacy requests" }
        try await put("\(sender)Message-ID: <b-\(id)>\nIn-Reply-To: <\(id)>\nSubject: Re: Request\n\nHi", in: "INBOX")
        try await put("\(sender)Message-ID: <c-\(id)>\nSubject: Your order\n\nHi", in: "INBOX")
        let report = try await center.check()
        #expect(report.problems.isEmpty)
        #expect(try await messageIDs(in: "Privacy requests") == ["b-\(id)"])
        // Not sure it belongs to the case, so it stays until the person says so.
        #expect(try await messageIDs(in: "INBOX").contains("c-\(id)"))
        // The moved mail isn't taken for a new one.
        #expect(try await center.check(thorough: true).updatedCases.isEmpty)
    }
}
