import Directory
@testable import Engine
import Foundation
import Mail
import Model
import Storage
import Testing

/// What these tests save doesn't need encryption.
private struct NoCipher: FileCipher {
    func encrypt(_ data: Data) -> Data { data }
    func decrypt(_ data: Data) -> Data { data }
}

/// A mailbox in memory that can be told to fail.
actor FakeMailbox: MailConnector, Outbox {
    enum Failure { case refuse, cutBeforeText, cutAfterText }

    var sent: [Data] = []
    var inbox: [Data] = []
    var failure: Failure?
    private(set) var searches: [[String: FolderCursor]] = []

    func set(_ failure: Failure?) { self.failure = failure }
    func receive(_ raw: String) { inbox.append(Data(raw.replacingOccurrences(of: "\n", with: "\r\n").utf8)) }

    func verify() {}
    func folders() -> [MailFolder] { [] }
    func folder(named name: String) -> String { name }
    func findMail(for watches: [CaseWatch], cursors: [String: FolderCursor]) -> (mails: [FoundMail], cursors: [String: FolderCursor]) {
        searches.append(cursors)
        return (inbox.map { FoundMail(data: $0) }, ["INBOX": .init(validity: 1, next: UInt32(inbox.count + 1))])
    }
    func filedMail(in folder: String, after cursor: FolderCursor?) -> (mails: [Data], cursor: FolderCursor) { ([], .init(validity: 1, next: 1)) }
    func file(messageIDs: Set<String>, into folder: String) {}
    func openOutbox() -> any Outbox { self }
    func close() {}

    func send(_ message: Data, from sender: String, to recipient: String, date: Date, willTransmit: @escaping @Sendable () async throws -> Void) async throws {
        if failure == .refuse { throw MailError.refused("550 no such user") }
        if failure == .cutBeforeText { throw MailError.disconnected }
        try await willTransmit()
        if failure == .cutAfterText { throw MailError.disconnected }
        sent.append(message)
    }
}

final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var date: Date
    init(_ date: Date) { self.date = date }
    var now: Date { lock.withLock { date } }
    func advance(days: Double) { lock.withLock { date += days * 86400 } }
}

struct FixedLabeler: ReplyLabeler {
    let kind: ReplyKind?
    func read(subject: String, text: String, right: PrivacyRight) async -> ReplyReading? {
        kind.map { ReplyReading(kind: $0, quote: "Please send your ID.", highlight: "your ID") }
    }
}

struct RequestCenterTests {
    let mailbox = FakeMailbox()
    let clock = Clock(Date(timeIntervalSince1970: 1_789_470_000)) // 15 September 2026
    let store: LibraryStore
    let center: RequestCenter
    let calendar: Calendar

    init() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin")!
        self.calendar = calendar
        store = try LibraryStore(folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), cipher: NoCipher())
        center = RequestCenter(
            store: store, rules: .init(calendar: calendar), labeler: FixedLabeler(kind: .asksForIdentity), pause: .zero,
            now: { [clock] in clock.now }, connect: { [mailbox] _ in mailbox }
        )
        let server = MailAccount.Server(host: "x", port: 1, security: .tls, username: "ada")
        try await store.save([MailAccount(address: "ada@me.net", incoming: server, outgoing: server, savesSentMail: true)])
        try await store.save(AppSettings(fullName: "Ada", emails: ["ada@me.net"]))
    }

    func sendRequest(domain: String = "spotify.com") async throws -> PrivacyCase {
        var item = try await center.queueBuilder().item(forDomain: domain, source: .manual, now: clock.now)
        item.mark = .erase
        try await center.enqueue([item])
        try await center.approve(try await center.prepare([item.id]))
        try await center.sendQueued()
        return try #require(try await store.cases().cases.first)
    }

    func step(_ id: PrivacyCase.ID) async throws -> NextStep? {
        try await store.privacyCase(id)?.nextStep(now: clock.now, rules: center.rules)
    }

    @Test func sendsWhatWasApprovedAndKeepsTheCopy() async throws {
        let item = try await sendRequest()
        let sent = try #require(await mailbox.sent.first)
        #expect(await store.original(of: item.mails[0].id, in: item.id) == sent)
        #expect(MIMEMessage(sent).to.map(\.address) == ["privacy@spotify.com"])
        #expect(try await store.queue().isEmpty)
        #expect(try await step(item.id) == .wait(until: calendar.date(from: DateComponents(year: 2026, month: 10, day: 15))!))
        // The company has an open case now, so it isn't queued again.
        #expect(try await center.enqueue([center.queueBuilder().item(forDomain: "spotify.com", source: .manual, now: clock.now)]) == 0)
    }

    /// A company whose mail arrived at an alias of the mailbox.
    func sendRequestFromAlias() async throws -> PrivacyCase {
        var item = try await center.queueBuilder().item(forDomain: "spotify.com", source: .filedMail, accountEmails: ["music@ada.example.org"], now: clock.now)
        item.mark = .erase
        item.deliveredTo = "music@ada.example.org"
        item.mailboxID = try await store.accounts()[0].id
        try await center.enqueue([item])
        try await center.approve(try await center.prepare([item.id]))
        try await center.sendQueued()
        return try #require(try await store.cases().cases.first)
    }

    @Test func aRequestToAnAliasNeverShowsTheRealAddress() async throws {
        let item = try await sendRequestFromAlias()
        clock.advance(days: 40)
        try await center.check()
        try await center.approve(try await center.draft(.reminder, for: item.id), for: item.id)
        try await center.sendQueued()
        let sent = await mailbox.sent
        #expect(sent.count == 2)
        for data in sent {
            #expect(MIMEMessage(data).from?.address == "music@ada.example.org")
            #expect(!String(decoding: data, as: UTF8.self).contains("me.net"))
        }
    }

    @Test func aRefusedAliasCanFallBackToTheMailbox() async throws {
        await mailbox.set(.refuse)
        let item = try await sendRequestFromAlias()
        let before = MIMEMessage(try #require(await store.original(of: item.mails[0].id, in: item.id)))
        await mailbox.set(nil)
        try await center.resolveSending(item.mails[0].id, in: item.id, .sendFromMailboxAddress)
        try await center.sendQueued()
        let after = MIMEMessage(try #require(await mailbox.sent.first))
        #expect(after.from?.address == "ada@me.net" && after.text == before.text && after.subject == before.subject)
        let saved = try #require(try await store.privacyCase(item.id))
        #expect(saved.senderAddress == nil && saved.mails[0].messageID == after.messageID && saved.mails[0].delivery == .sent)
    }

    @Test func aRequestCanChangeItsLanguage() async throws {
        var item = try await center.queueBuilder().item(forDomain: "spotify.com", source: .manual, now: clock.now)
        item.mark = .erase
        try await center.enqueue([item])
        let request = try #require(try await center.prepare([item.id]).first)
        let german = center.rewritten(request, in: .german), english = center.rewritten(german, in: .english)
        #expect(german.letter.body.contains("DSGVO") && english.letter.body.contains("GDPR"))
        #expect(german.privacyCase.language == .german && german.privacyCase.reference == request.privacyCase.reference)
    }

    @Test func aRequestCanChangeItsName() async throws {
        var item = try await center.queueBuilder().item(forDomain: "spotify.com", source: .manual, now: clock.now)
        item.mark = .erase
        try await center.enqueue([item])
        let request = center.rewritten(try #require(try await center.prepare([item.id]).first), in: .german)
        let renamed = center.rewritten(request, signedBy: "Grace Example")
        #expect(renamed.letter.body.contains("Grace Example") && !renamed.letter.body.contains(request.privacyCase.requester.fullName))
        #expect(renamed.privacyCase.language == .german)
    }

    @Test func requestsGoOutInTheOrderOfTheReview() async throws {
        let builder = try await center.queueBuilder()
        let items = (1...8).map { number in
            var item = builder.item(forDomain: "shop\(number).example", source: .manual, now: clock.now)
            item.mark = .erase
            item.contactEmail = "privacy@shop\(number).example"
            return item
        }
        try await center.enqueue(items)
        let requests = Array(try await center.prepare(Set(items.map(\.id))).reversed())
        try await center.approve(requests)
        try await center.sendQueued()
        #expect(await mailbox.sent.compactMap { MIMEMessage($0).to.first?.address } == requests.map(\.privacyCase.company.email))
    }

    @Test func aRefusedMailCanGoToAnotherAttempt() async throws {
        await mailbox.set(.refuse)
        let item = try await sendRequest()
        #expect(try await step(item.id) == .resolveSending(item.mails[0].id))
        await mailbox.set(nil)
        try await center.resolveSending(item.mails[0].id, in: item.id, .sendAgain)
        try await center.sendQueued()
        #expect(await mailbox.sent.count == 1)
    }

    @Test func aCutConnectionNeverSendsTwice() async throws {
        await mailbox.set(.cutAfterText)
        let item = try await sendRequest()
        #expect(item.mails[0].delivery == .sending)
        await mailbox.set(nil)
        try await center.sendQueued()
        #expect(await mailbox.sent.isEmpty)
        try await center.resolveSending(item.mails[0].id, in: item.id, .itWasSent)
        #expect(try await store.privacyCase(item.id)?.deliveredRequest != nil)
    }

    @Test func aMailThatNeverLeftWaitsForTheNextTime() async throws {
        await mailbox.set(.cutBeforeText)
        let item = try await sendRequest()
        #expect(item.mails[0].delivery == .queued)
        await mailbox.set(nil)
        try await center.sendQueued()
        #expect(await mailbox.sent.count == 1)
    }

    @Test func aReplyIsSavedLabeledAndAnsweredInItsThread() async throws {
        let item = try await sendRequest()
        clock.advance(days: 2)
        await mailbox.receive("From: Privacy <team@spotify.com>\nReply-To: ticket-5@spotify.com\nMessage-ID: <r1@spotify.com>\nIn-Reply-To: <\(item.mails[0].messageID)>\nSubject: Re: x\n\nPlease send your ID.")
        let report = try await center.check()
        #expect(report.updatedCases == [item.id])
        // The same mail again changes nothing.
        #expect(try await center.check().updatedCases.isEmpty)

        let saved = try #require(try await store.privacyCase(item.id))
        let reply = try #require(saved.mails.last)
        #expect(reply.replyKind == .asksForIdentity && reply.labeledBy == .model)
        #expect(reply.quote == "Please send your ID." && reply.highlight == "your ID")
        #expect(await center.contents(of: reply.id, in: item.id)?.text == "Please send your ID.")

        let draft = try await center.draft(.answer, for: item.id, answering: reply.id)
        #expect(draft.recipient == "ticket-5@spotify.com")
        try await center.approve(draft, for: item.id)
        try await center.sendQueued()
        let answer = MIMEMessage(try #require(await mailbox.sent.last))
        #expect(answer.answeredMessageIDs == [item.mails[0].messageID, "r1@spotify.com"])
        #expect(try await step(item.id) == .wait(until: calendar.date(from: DateComponents(year: 2026, month: 10, day: 15))!))
    }

    @Test func anAutomaticMailWithALinkToConfirmWaitsForThePerson() async throws {
        let item = try await sendRequest()
        let head = "From: a@spotify.com\nIn-Reply-To: <\(item.mails[0].messageID)>\nAuto-Submitted: auto-replied\nSubject: Re: x"
        await mailbox.receive("\(head)\nMessage-ID: <r1@spotify.com>\n\nWe got it. See https://spotify.com/help")
        await mailbox.receive("\(head)\nMessage-ID: <r2@spotify.com>\n\nPlease open https://spotify.com/verify?id=5")
        try await center.check()
        let mails = try #require(try await store.privacyCase(item.id)?.mails)
        #expect(mails.first { $0.messageID == "r1@spotify.com" }?.replyKind == .acknowledgement)
        #expect(mails.first { $0.messageID == "r2@spotify.com" }?.replyKind == .asksForIdentity)
    }

    @Test func aCompanyThatAnsweredGetsNoReminder() async throws {
        let item = try await sendRequest()
        clock.advance(days: 31)
        #expect(try await step(item.id) == .checkMailbox)
        try await center.check()
        // A passed deadline searches everything, not only what is new.
        #expect(await mailbox.searches.last == [:])
        #expect(try await step(item.id) == .sendReminder)

        let draft = try await center.draft(.reminder, for: item.id)
        await mailbox.receive("From: a@spotify.com\nMessage-ID: <r1@spotify.com>\nSubject: \(item.reference)\n\nDone.")
        await #expect(throws: RequestError.replyArrived) { try await center.approve(draft, for: item.id) }
        #expect(await mailbox.sent.count == 1)
    }

    @Test func aBounceAsksForAnotherAddressAndSendsAgain() async throws {
        let item = try await sendRequest()
        await mailbox.receive("""
        From: MAILER-DAEMON@mx.me.net
        Message-ID: <b1@mx>
        Content-Type: multipart/report; report-type=delivery-status; boundary=b

        --b
        Content-Type: message/delivery-status

        Action: failed
        --b
        Content-Type: message/rfc822

        Message-ID: <\(item.mails[0].messageID)>

        --b--
        """)
        try await center.check()
        guard case .correctAddress(let bounce)? = try await step(item.id) else { Issue.record("no bounce"); return }
        clock.advance(days: 5)
        try await center.correctAddress("dpo@spotify.com", for: item.id, bounce: bounce)
        try await center.sendQueued()
        let again = MIMEMessage(try #require(await mailbox.sent.last))
        #expect(again.to.map(\.address) == ["dpo@spotify.com"])
        #expect(again.text == MIMEMessage(try #require(await mailbox.sent.first)).text)
        #expect(try await step(item.id) == .wait(until: calendar.date(from: DateComponents(year: 2026, month: 10, day: 20))!))
    }

    @Test func aDismissedMailStaysAway() async throws {
        let item = try await sendRequest()
        await mailbox.receive("From: shop@spotify.com\nMessage-ID: <offer@spotify.com>\nSubject: Receipt\n\nThanks.")
        try await center.check()
        let mail = try #require(try await store.privacyCase(item.id)?.mails.last)
        #expect(mail.needsConfirmation && mail.replyKind == nil)
        try await center.confirm(mail.id, in: item.id, belongs: false)
        #expect(try await center.check().updatedCases.isEmpty)
        #expect(await store.original(of: mail.id, in: item.id) == nil)
    }

    @Test func stoppingPutsTheRestBackIntoTheQueue() async throws {
        let builder = try await center.queueBuilder()
        let items = ["one.example", "two.example", "three.example"].map { domain in
            var item = builder.item(forDomain: domain, source: .manual, now: clock.now)
            item.mark = .erase
            item.contactEmail = "privacy@\(domain)"
            return item
        }
        try await center.enqueue(items)
        try await center.approve(try await center.prepare(Set(items.map(\.id))))
        try await center.sendQueued { [center] in await center.stopSending() }
        #expect(await mailbox.sent.count == 1)
        #expect(try await store.cases().cases.map(\.mails[0].delivery) == [.sent])
        #expect(try await store.cases().cases[0].queueItem == nil)
        let queue = try await store.queue()
        #expect(queue.count == 2 && Set(queue.map(\.id)).isSubset(of: Set(items.map(\.id))))
    }

    @Test func aCompanyCanGetAnotherWeek() async throws {
        let item = try await sendRequest()
        clock.advance(days: 31)
        try await center.check()
        #expect(try await step(item.id) == .sendReminder)
        try await center.giveMoreTime(item.id)
        #expect(try await step(item.id) == .wait(until: calendar.date(from: DateComponents(year: 2026, month: 10, day: 23))!))
    }

    @Test func aCopyOfTheDataCanLeadToErasure() async throws {
        let item = try await sendRequestFromAlias()
        let next = try await center.eraseAfterAccess(item.id)
        #expect(try await store.privacyCase(item.id)?.outcome?.kind == .dataReceived)
        let request = try #require(try await center.prepare([next]).first)
        #expect(request.privacyCase.right == .erasure && request.privacyCase.senderAddress == "music@ada.example.org")
    }

    @Test func aMailboxThatIsConnectedAgainKeepsItsCases() async throws {
        let item = try await sendRequest(), old = try await store.accounts()[0]
        let new = MailAccount(address: "Ada@me.net", incoming: old.incoming, outgoing: old.outgoing, savesSentMail: true)
        // A second sign-in to the same mailbox isn't a second mailbox.
        #expect(try await center.continuing(new).id == old.id)

        try await center.disconnect(old)
        #expect(try await store.accounts().isEmpty)
        let again = try await center.continuing(new)
        #expect(again.id == item.mailboxID)
        try await center.connect(again)
        #expect(try await store.accounts().map(\.id) == [item.mailboxID])
        #expect(try await store.settings().formerMailboxes?.isEmpty == true)

        // As an earlier version left it: disconnected, without its ID in the settings.
        try await store.save([MailAccount]())
        #expect(try await center.continuing(new).id == item.mailboxID)
        var other = new
        other.address = "bob@me.net"
        #expect(try await center.continuing(other).id == other.id)
    }

    @Test func aPhotoIsSavedWithItsNote() async throws {
        let item = try await sendRequest()
        try await center.addNote("Letter of 4 January", photo: Data([1, 2]), to: item.id)
        let note = try #require(try await store.privacyCase(item.id)?.notes.first)
        #expect(await store.photo(of: note.id, in: item.id) == Data([1, 2]))
    }

    @Test func aMissingContactStopsTheRequest() async throws {
        var item = try await center.queueBuilder().item(forDomain: "nobody-knows.org", source: .manual, now: clock.now)
        item.mark = .erase
        try await center.enqueue([item])
        await #expect(throws: RequestError.missingContact("nobody-knows.org")) { try await center.prepare([item.id]) }
    }

    @Test func noticesComeTheMorningAfter() async throws {
        let item = try await sendRequest()
        let notices = DeadlineNotice.all(for: [item], now: clock.now, rules: center.rules)
        #expect(notices.map(\.date) == [calendar.date(from: DateComponents(year: 2026, month: 10, day: 16, hour: 9))!])
    }
}
