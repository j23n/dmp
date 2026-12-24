import Directory
import Foundation
import Letters
import Mail
import Model
import Storage

/// Labels a reply. In the app this is Apple's on-device model; without one the person picks the label.
public protocol ReplyLabeler: Sendable {
    /// Nil when the model can't say.
    func read(subject: String, text: String, right: PrivacyRight) async -> ReplyReading?
}

/// A request written and shown to the person, but not approved yet.
public struct PreparedRequest: Identifiable, Hashable, Sendable {
    public var id: QueueItem.ID
    public var item: QueueItem
    public var privacyCase: PrivacyCase
    /// The person can change it before approving.
    public var letter: Letter
}

/// A letter for an open case, as a draft.
public struct Draft: Hashable, Sendable {
    public var kind: CaseMail.Kind
    public var letter: Letter
    /// The reply it answers.
    public var answers: CaseMail.ID?
    public var recipient: String
}

public struct CheckReport: Hashable, Sendable {
    /// Cases that got new mail.
    public var updatedCases: Set<PrivacyCase.ID> = []
    public var newQueueItems = 0
    /// Filed mails without a company to find.
    public var unclearFiledMails: [UnclearMail] = []
    /// What went wrong, by mailbox address.
    public var problems: [String: MailError] = [:]

    public init() {}
}

public enum RequestError: Error, Hashable, Sendable {
    case noMailbox
    case missingName
    case missingContact(String)
    case missingPassword(String)
    /// The company answered in the meantime, so the reminder wasn't sent.
    case replyArrived
    case notFound
}

/// Runs the requests: writes them, sends what the person approved, looks for replies, and keeps a copy
/// of every mail. All of it on the device.
public actor RequestCenter {
    public typealias ConnectorFactory = @Sendable (MailAccount) async throws -> any MailConnector

    public nonisolated let store: LibraryStore
    private let connect: ConnectorFactory
    private let directory: CompanyDirectory
    private let writer: LetterWriter
    private let labeler: (any ReplyLabeler)?
    private let now: @Sendable () -> Date
    /// Time between two mails, so a batch doesn't look like a mass mail.
    private let pause: Duration
    public nonisolated let rules: DeadlineRules

    private var isSending = false
    private var isStopping = false
    private var isChecking = false

    public init(
        store: LibraryStore,
        directory: CompanyDirectory = .bundled,
        rules: DeadlineRules = .init(),
        labeler: (any ReplyLabeler)? = nil,
        pause: Duration = .seconds(4),
        now: @escaping @Sendable () -> Date = { Date() },
        connect: @escaping ConnectorFactory
    ) {
        self.store = store
        self.directory = directory
        self.rules = rules
        self.labeler = labeler
        self.pause = pause
        self.now = now
        self.connect = connect
        writer = LetterWriter(calendar: rules.calendar)
    }

    // MARK: Mailboxes

    /// The mailbox to save for one the person signed in to. When its address is connected already, or was
    /// before, it's the same mailbox, so its cases find their replies again.
    public func continuing(_ account: MailAccount) async throws -> MailAccount {
        let accounts = try await store.accounts(), address = account.address.lowercased()
        if accounts.contains(where: { $0.id == account.id }) { return account }
        if var known = accounts.first(where: { $0.address.lowercased() == address }) {
            known.incoming = account.incoming
            known.outgoing = account.outgoing
            // The servers may be others, which count the mails differently.
            known.replyCursors = [:]
            known.watchedCursor = nil
            return known
        }
        var account = account
        if let former = try await store.settings().formerMailboxes?[address] {
            account.id = former
        } else {
            // A mailbox disconnected before the settings kept its ID.
            let connected = Set(accounts.map(\.id))
            let left = try await store.cases().cases.first { item in
                !connected.contains(item.mailboxID) && item.mails.contains { $0.isOutgoing && $0.from.lowercased() == address }
            }
            if let left { account.id = left.mailboxID }
        }
        return account
    }

    /// Saves a mailbox whose sign-in worked.
    public func connect(_ account: MailAccount) async throws {
        var accounts = try await store.accounts()
        accounts.removeAll { $0.id == account.id }
        accounts.append(account)
        try await store.save(accounts)
        var settings = try await store.settings()
        if !settings.emails.contains(account.address) { settings.emails.append(account.address) }
        settings.formerMailboxes?[account.address.lowercased()] = nil
        try await store.save(settings)
    }

    /// Forgets a mailbox. Its cases stay.
    public func disconnect(_ account: MailAccount) async throws {
        var settings = try await store.settings()
        settings.formerMailboxes = (settings.formerMailboxes ?? [:]).merging([account.address.lowercased(): account.id]) { $1 }
        try await store.save(settings)
        try await store.save(try await store.accounts().filter { $0.id != account.id })
    }

    // MARK: Queue

    public func queueBuilder() async throws -> QueueBuilder {
        QueueBuilder(directory: directory, country: try await store.settings().countryCode)
    }

    /// Adds companies to the queue, except those with an open case.
    @discardableResult
    public func enqueue(_ items: [QueueItem]) async throws -> Int {
        let openCases = try await store.cases().cases.filter(\.isOpen)
        let fresh = items.filter { item in
            !openCases.contains { $0.company.domain == item.domain || ($0.company.directoryID != nil && $0.company.directoryID == item.directoryID) }
        }
        let before = try await store.queue().count
        let after = try await store.updateQueue { $0 = QueueBuilder.merge(fresh, into: $0) }
        return after.count - before
    }

    // MARK: Requests

    /// The person named the company behind a filed mail, or ignores the mail.
    public func resolve(_ mail: UnclearMail, as item: QueueItem?) async throws {
        if var item {
            item.mark = item.isSensitive ? .undecided : .erase
            item.filedSubject = mail.subject
            item.deliveredTo = mail.deliveredTo
            item.mailboxID = mail.mailboxID
            if let address = mail.deliveredTo { item.accountEmails = [address] }
            try await enqueue([item])
        }
        try await store.save(try await store.unclearMails().filter { $0.id != mail.id })
    }

    /// Writes the requests for these entries. Nothing is saved or sent.
    public func prepare(_ ids: Set<QueueItem.ID>) async throws -> [PreparedRequest] {
        let settings = try await store.settings()
        let accounts = try await store.accounts()
        guard !accounts.isEmpty else { throw RequestError.noMailbox }
        let name = settings.fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw RequestError.missingName }

        return try await store.queue().filter { ids.contains($0.id) }.compactMap { item in
            guard let right = item.mark.right else { return nil }
            guard let email = item.contactEmail, EmailAddress.isValid(email) else { throw RequestError.missingContact(item.companyName) }
            guard let sender = RequestSender(for: item, accounts: accounts, settings: settings) else { throw RequestError.noMailbox }
            let privacyCase = PrivacyCase(
                reference: CaseReference.make(),
                company: .init(name: item.companyName, domain: item.domain, email: email, directoryID: item.directoryID),
                right: right,
                language: item.language ?? settings.letterLanguage,
                requester: .init(fullName: name, accountEmails: sender.listed, customerNumber: item.customerNumber),
                mailboxID: sender.account.id,
                senderAddress: sender.alias,
                createdAt: now()
            )
            return PreparedRequest(id: item.id, item: item, privacyCase: privacyCase, letter: writer.request(for: privacyCase))
        }
    }

    /// The same request written in another language. What the person changed in the letter is lost.
    public nonisolated func rewritten(_ request: PreparedRequest, in language: LetterLanguage) -> PreparedRequest {
        var request = request
        request.item.language = language
        request.privacyCase.language = language
        request.letter = writer.request(for: request.privacyCase)
        return request
    }

    /// The same request with another address of the person. What they changed in the letter is lost.
    public nonisolated func rewritten(_ request: PreparedRequest, naming address: String, accounts: [MailAccount], settings: AppSettings) -> PreparedRequest {
        var request = request
        request.item.chosenAddress = address
        guard let sender = RequestSender(for: request.item, accounts: accounts, settings: settings) else { return request }
        request.privacyCase.requester.accountEmails = sender.listed
        request.privacyCase.mailboxID = sender.account.id
        request.privacyCase.senderAddress = sender.alias
        request.letter = writer.request(for: request.privacyCase)
        return request
    }

    /// The same request with the person's new name. What they changed in the letter is lost.
    public nonisolated func rewritten(_ request: PreparedRequest, signedBy name: String) -> PreparedRequest {
        var request = request
        request.privacyCase.requester.fullName = name
        request.letter = writer.request(for: request.privacyCase)
        return request
    }

    /// Takes the person's approval: each request becomes a case with a mail that waits to go out. Call
    /// `sendQueued` to send them.
    public func approve(_ requests: [PreparedRequest]) async throws {
        let approved = now()
        for (index, request) in requests.enumerated() {
            var privacyCase = request.privacyCase
            // A second apart, which is as exact as the store is, so that they go out in the order the person saw.
            privacyCase.createdAt = approved.addingTimeInterval(TimeInterval(index + 1 - requests.count))
            privacyCase.queueItem = request.item
            try await enqueue(request.letter, kind: .request, to: privacyCase.company.email, in: privacyCase, isNew: true)
            try await store.updateQueue { $0.removeAll { $0.id == request.id } }
        }
    }

    /// Writes a mail, saves its copy and marks it as waiting. The copy is the exact mail that goes out.
    private func enqueue(
        _ letter: Letter, kind: CaseMail.Kind, to recipient: String, answering reply: CaseMail? = nil, in item: PrivacyCase, isNew: Bool = false
    ) async throws {
        guard let account = try await store.accounts().first(where: { $0.id == item.mailboxID }) else { throw RequestError.noMailbox }
        let sender = item.senderAddress ?? account.address
        let thread = item.mails.filter { $0.delivery == .sent || $0.delivery == .received }.map(\.messageID)
        let outgoing = OutgoingMail(
            from: .init(name: item.requester.fullName, address: sender), to: recipient, subject: letter.subject, body: letter.body,
            messageID: OutgoingMail.newMessageID(for: sender),
            inReplyTo: reply?.messageID ?? thread.last, references: thread, date: now()
        )
        let mail = CaseMail(
            kind: kind, delivery: .queued, messageID: outgoing.messageID, inReplyTo: outgoing.inReplyTo,
            from: sender, to: recipient, subject: letter.subject, date: outgoing.date
        )
        try await store.save(original: outgoing.data(), of: mail.id, in: item.id)
        if isNew {
            var item = item
            item.mails = [mail]
            try await store.save(item)
        } else {
            let answered = reply?.id, date = now()
            try await store.update(item.id) { item in
                item.mails.append(mail)
                if let answered { item.settle(answered, at: date) }
            }
        }
    }

    /// Sends every approved mail, one at a time. Returns the problems by mailbox address.
    /// - Parameter onProgress: Called when a mail starts to go out, and when it's settled.
    @discardableResult
    public func sendQueued(onProgress: @escaping @Sendable () async -> Void = {}) async throws -> [String: MailError] {
        // One batch at a time. A second one waits, since the first doesn't know its mails.
        while isSending { try await Task.sleep(for: .milliseconds(100)) }
        isSending = true
        isStopping = false
        defer { isSending = false }

        var problems: [String: MailError] = [:]
        for account in try await store.accounts() {
            let waiting = try await store.cases().cases.reversed().filter { $0.mailboxID == account.id }.flatMap { item in
                item.mails.filter { $0.isOutgoing && $0.delivery == .queued }.map { (item.id, $0) }
            }
            guard !waiting.isEmpty else { continue }
            var outbox: (any Outbox)?
            for (index, (caseID, mail)) in waiting.enumerated() {
                do {
                    if index > 0, !isStopping { try await Task.sleep(for: pause) }
                    if isStopping { break }
                    if outbox == nil { outbox = try await connect(account).openOutbox() }
                    guard let outbox, let data = await store.original(of: mail.id, in: caseID) else { throw MailError.disconnected }
                    let store = store
                    try await outbox.send(data, from: mail.from, to: mail.to, date: mail.date) {
                        // Saved before the mail can have gone out: after a crash it isn't sent twice.
                        try await store.update(caseID) { $0[mail: mail.id]?.delivery = .sending }
                        await onProgress()
                    }
                    let sentAt = now()
                    try await store.update(caseID) { item in
                        item[mail: mail.id]?.delivery = .sent
                        item[mail: mail.id]?.date = sentAt
                        item.queueItem = nil
                    }
                } catch MailError.refused(let reason) {
                    // The server said no to this mail. The next one may be fine.
                    try await store.update(caseID) { item in
                        item[mail: mail.id]?.delivery = .failed
                        item[mail: mail.id]?.failure = reason
                    }
                } catch {
                    // Without a connection the rest waits for the next time. A mail that was on its way
                    // stays `sending`, and the person decides.
                    problems[account.address] = Self.mailError(error)
                    break
                }
                await onProgress()
            }
            await outbox?.close()
        }
        if isStopping { try await returnUnsent() }
        return problems
    }

    /// Lets the mail that is on its way finish, and puts the requests after it back into the queue.
    public func stopSending() { isStopping = isSending }

    private func returnUnsent() async throws {
        for item in try await store.cases().cases.reversed() {
            guard let queueItem = item.queueItem, item.mails.count == 1, item.mails[0].delivery == .queued else { continue }
            try await store.updateQueue { $0.append(queueItem) }
            try await store.deleteCase(item.id)
        }
    }

    /// What the person decided about a mail that failed or may not have gone out.
    public enum SendingDecision: Sendable {
        case sendAgain
        /// The provider doesn't let the person send from their alias: from now on, this case's mail goes
        /// out from the mailbox's own address, which the company then sees.
        case sendFromMailboxAddress
        case itWasSent
        /// Drop the mail; a case that never sent its request goes with it.
        case discard
    }

    public func resolveSending(_ mailID: CaseMail.ID, in caseID: PrivacyCase.ID, _ decision: SendingDecision) async throws {
        guard !isSending else { return }
        switch decision {
        case .sendAgain:
            try await store.update(caseID) { item in
                item[mail: mailID]?.delivery = .queued
                item[mail: mailID]?.failure = nil
            }
        case .sendFromMailboxAddress:
            guard let item = try await store.privacyCase(caseID), let mail = item[mail: mailID], mail.delivery == .failed,
                  let data = await store.original(of: mailID, in: caseID) else { throw RequestError.notFound }
            guard let account = try await store.accounts().first(where: { $0.id == item.mailboxID }) else { throw RequestError.noMailbox }
            let original = MIMEMessage(data)
            let outgoing = OutgoingMail(
                from: .init(name: item.requester.fullName, address: account.address), to: mail.to, subject: mail.subject, body: original.text,
                messageID: OutgoingMail.newMessageID(for: account.address), inReplyTo: mail.inReplyTo,
                references: MIMEMessage.messageIDs(in: original.header("References") ?? ""), date: now()
            )
            try await store.save(original: outgoing.data(), of: mailID, in: caseID)
            try await store.update(caseID) { item in
                item.senderAddress = nil
                item[mail: mailID]?.from = account.address
                item[mail: mailID]?.messageID = outgoing.messageID
                item[mail: mailID]?.date = outgoing.date
                item[mail: mailID]?.delivery = .queued
                item[mail: mailID]?.failure = nil
            }
        case .itWasSent:
            try await store.update(caseID) { item in
                item[mail: mailID]?.delivery = .sent
                item.queueItem = nil
            }
        case .discard:
            let item = try await store.update(caseID) { item in
                // The reply it answered needs an answer again.
                if let mail = item[mail: mailID], mail.kind == .answer, let answered = mail.inReplyTo, let reply = item.mails.first(where: { $0.messageID == answered }) {
                    item[mail: reply.id]?.handledAt = nil
                }
                item[mail: mailID] = nil
            }
            try await store.removeOriginal(of: mailID, in: caseID)
            if item?.mails.isEmpty == true { try await store.deleteCase(caseID) }
        }
    }

    // MARK: Checking the mailbox

    /// Looks for replies to open cases and for mail in the watched folders. With `thorough`, it searches
    /// everything since each request instead of only what is new.
    @discardableResult
    public func check(thorough: Bool = false) async throws -> CheckReport {
        // One check at a time. A second one waits rather than reporting that there's nothing new.
        while isChecking { try await Task.sleep(for: .milliseconds(100)) }
        isChecking = true
        defer { isChecking = false }

        var report = CheckReport()
        for account in try await store.accounts() {
            do {
                let connector = try await connect(account)
                // Replies first: they have deadlines.
                try await findReplies(in: account, connector, thorough: thorough, &report)
                try await readWatchedFolder(of: account, connector, &report)
                try await fileMails(of: account, connector)
                let date = now()
                try await store.updateAccount(account.id) { $0.lastCheckedAt = date }
            } catch {
                report.problems[account.address] = Self.mailError(error)
            }
        }
        await labelReplies()
        return report
    }

    private func findReplies(in account: MailAccount, _ connector: any MailConnector, thorough: Bool, _ report: inout CheckReport) async throws {
        let started = now()
        let open = try await store.cases().cases.filter { $0.isOpen && $0.mailboxID == account.id }
        // A passed deadline leads to a reminder, so before it nothing may be overlooked.
        let isDue = open.contains { $0.nextStep(now: started, rules: rules) == .checkMailbox }
        let cursors = thorough || isDue ? [:] : account.replyCursors
        let watches = open.compactMap { CaseWatch($0, mailbox: account.address) }
        let result = try await connector.findMail(for: watches, cursors: cursors)

        for found in result.mails {
            let message = MIMEMessage(found.data)
            guard let match = ReplyMatcher.match(message, among: watches) else { continue }
            let mail = Self.caseMail(from: message, match, isSpam: found.isSpam, now: started)
            try await store.save(original: found.data, of: mail.id, in: match.caseID)
            let isNew = try await store.update(match.caseID) { item in
                guard !item.mails.contains(where: { $0.messageID == mail.messageID }) else { return }
                item.mails.append(mail)
                item.mails.sort { $0.date < $1.date }
            }?.mails.contains { $0.id == mail.id } ?? false
            guard isNew else {
                try await store.removeOriginal(of: mail.id, in: match.caseID)
                continue
            }
            report.updatedCases.insert(match.caseID)
            if account.filingFolder != nil, match.isCertain {
                try await store.updateAccount(account.id) { $0.pendingFiling.insert(mail.messageID) }
            }
        }

        // Only now, so a check that failed half way starts over.
        if !watches.isEmpty { try await store.updateAccount(account.id) { $0.replyCursors = result.cursors } }
        for watch in watches {
            try await store.update(watch.caseID) { $0.lastCheckedAt = started }
        }
    }

    private static func caseMail(from message: MIMEMessage, _ match: ReplyMatcher.Match, isSpam: Bool, now: Date) -> CaseMail {
        var mail = CaseMail(
            kind: .reply, delivery: .received, messageID: ReplyMatcher.identifier(of: message),
            inReplyTo: MIMEMessage.messageIDs(in: message.header("In-Reply-To") ?? "").first,
            from: message.from?.address ?? "", to: message.to.first?.address ?? "", subject: message.subject,
            // A date in the future would put the mail after everything that comes later.
            date: min(message.date ?? now, now), needsConfirmation: !match.isCertain, foundInSpam: isSpam
        )
        switch match.kind {
        case .bounce(let original):
            mail.kind = .bounce
            mail.inReplyTo = original
        // A machine also sends the link that confirms an address, and that one waits for the person.
        case .reply where message.isAutomaticReply && !message.links.contains(where: \.asksToConfirm):
            mail.replyKind = .acknowledgement
            mail.labeledBy = .rule
        case .reply: break
        }
        if mail.kind == .reply { mail.quote = ReplyReading.opening(of: message.newText) }
        return mail
    }

    private func readWatchedFolder(of account: MailAccount, _ connector: any MailConnector, _ report: inout CheckReport) async throws {
        guard let folder = account.watchedFolder else { return }
        let filed = try await connector.filedMail(in: folder, after: account.watchedCursor)
        let own = try await store.settings().emails + [account.address]
        let reader = FiledMailReader(builder: try await queueBuilder(), ownAddresses: Set(own))
        var items: [QueueItem] = []
        for data in filed.mails {
            switch reader.read(data, now: now()) {
            case .company(var item):
                if item.deliveredTo != nil { item.mailboxID = account.id }
                items.append(item)
            case .unclear(let subject, let address):
                report.unclearFiledMails.append(UnclearMail(subject: subject, deliveredTo: address, mailboxID: account.id))
            }
        }
        report.newQueueItems += try await enqueue(items)
        let unclear = report.unclearFiledMails.filter { $0.mailboxID == account.id }
        if !unclear.isEmpty { try await store.save(try await store.unclearMails() + unclear) }
        try await store.updateAccount(account.id) { $0.watchedCursor = filed.cursor }
    }

    /// Moves request mail out of the inbox, for people who turned that on.
    private func fileMails(of account: MailAccount, _ connector: any MailConnector) async throws {
        guard let current = try await store.accounts().first(where: { $0.id == account.id }), let folder = current.filingFolder,
              !current.pendingFiling.isEmpty else { return }
        try await connector.file(messageIDs: current.pendingFiling, into: folder)
        try await store.updateAccount(account.id) { $0.pendingFiling.subtract(current.pendingFiling) }
    }

    private func labelReplies() async {
        guard let labeler, (try? await store.settings().labelsRepliesOnDevice) == true, let cases = try? await store.cases().cases else { return }
        for item in cases where item.isOpen {
            for mail in item.mails where mail.kind == .reply && mail.replyKind == nil && !mail.needsConfirmation && mail.handledAt == nil {
                guard let text = await contents(of: mail.id, in: item.id)?.newText,
                      let reading = await labeler.read(subject: mail.subject, text: text, right: item.right)?.verified(in: text) else { continue }
                _ = try? await store.update(item.id) { item in
                    // The person may have been faster.
                    guard item[mail: mail.id]?.replyKind == nil else { return }
                    item[mail: mail.id]?.replyKind = reading.kind
                    item[mail: mail.id]?.labeledBy = .model
                    if let quote = reading.quote {
                        item[mail: mail.id]?.quote = quote
                        item[mail: mail.id]?.highlight = reading.highlight
                    }
                }
            }
        }
    }

    private static func mailError(_ error: any Error) -> MailError {
        switch error {
        case let error as MailError: error
        case RequestError.missingPassword(let address): .signInRefused(address)
        case is CancellationError: .timedOut
        default: .cannotConnect(error.localizedDescription)
        }
    }

    // MARK: Replies

    /// A saved mail, read for showing it.
    public func contents(of mail: CaseMail.ID, in caseID: PrivacyCase.ID) async -> MIMEMessage? {
        await store.original(of: mail, in: caseID).map(MIMEMessage.init)
    }

    /// Whether a mail found by its sender belongs to the case. One that doesn't loses its copy, and
    /// isn't suggested again.
    public func confirm(_ mailID: CaseMail.ID, in caseID: PrivacyCase.ID, belongs: Bool) async throws {
        let messageID = try await store.privacyCase(caseID)?[mail: mailID]?.messageID
        let item = try await store.update(caseID) { item in
            if belongs {
                item[mail: mailID]?.needsConfirmation = false
            } else if let messageID {
                item.dismissedMessageIDs.insert(messageID)
                item[mail: mailID] = nil
            }
        }
        if !belongs {
            try await store.removeOriginal(of: mailID, in: caseID)
        } else if let item, let messageID {
            try await store.updateAccount(item.mailboxID) { if $0.filingFolder != nil { $0.pendingFiling.insert(messageID) } }
            await labelReplies()
        }
    }

    public func label(_ mailID: CaseMail.ID, in caseID: PrivacyCase.ID, as kind: ReplyKind) async throws {
        try await store.update(caseID) { item in
            item[mail: mailID]?.replyKind = kind
            item[mail: mailID]?.labeledBy = .person
            item[mail: mailID]?.handledAt = nil
        }
    }

    /// The person says a reply needs no answer.
    public func markHandled(_ mailID: CaseMail.ID, in caseID: PrivacyCase.ID) async throws {
        let date = now()
        try await store.update(caseID) { $0.settle(mailID, at: date) }
    }

    /// The company announced that it needs one or two more months.
    public func extend(_ caseID: PrivacyCase.ID, months: Int, announcedIn mailID: CaseMail.ID) async throws {
        let date = now()
        try await store.update(caseID) { item in
            item.extensionMonths = min(max(months, 0), 2)
            item.settle(mailID, at: date)
        }
    }

    /// Gives the company more time than it has by law, from today or from its last day.
    public func giveMoreTime(_ caseID: PrivacyCase.ID, days: Int = 7) async throws {
        let now = now(), rules = rules
        try await store.update(caseID) { item in
            let start = max(item.currentLastDay(rules: rules) ?? now, now)
            let end = rules.calendar.date(byAdding: .day, value: days, to: rules.calendar.startOfDay(for: start)) ?? start
            item.graceUntil = rules.nextWorkingDay(onOrAfter: end)
        }
    }

    /// Keeps something the mailbox doesn't show, such as a letter or a call.
    public func addNote(_ text: String, photo: Data? = nil, to caseID: PrivacyCase.ID) async throws {
        let note = CaseNote(date: now(), text: text, hasPhoto: photo != nil)
        if let photo { try await store.save(photo: photo, of: note.id, in: caseID) }
        try await store.update(caseID) { $0.notes.append(note) }
    }

    /// The person has a copy of their data and wants it erased now: closes this case and puts the
    /// company back into the queue. Returns the new entry.
    public func eraseAfterAccess(_ caseID: PrivacyCase.ID, because mailID: CaseMail.ID? = nil) async throws -> QueueItem.ID {
        guard let item = try await store.privacyCase(caseID) else { throw RequestError.notFound }
        try await close(caseID, as: .dataReceived, because: mailID)
        let known = item.company.directoryID.flatMap(directory.company(id:))
        let next = QueueItem(
            companyName: item.company.name, domain: item.company.domain, contactEmail: item.company.email, directoryID: item.company.directoryID,
            source: .manual, accountEmails: item.requester.accountEmails, deliveredTo: item.senderAddress, mailboxID: item.mailboxID,
            customerNumber: item.requester.customerNumber, language: item.language, mark: .erase, isSensitive: known?.isSensitive ?? false, addedAt: now()
        )
        try await enqueue([next])
        return next.id
    }

    public func close(_ caseID: PrivacyCase.ID, as kind: CaseOutcome.Kind, note: String? = nil, because mailID: CaseMail.ID? = nil) async throws {
        let date = now()
        try await store.update(caseID) { item in
            item.outcome = CaseOutcome(kind: kind, date: date, note: note)
            if let mailID { item.settle(mailID, at: date) }
        }
    }

    public func reopen(_ caseID: PrivacyCase.ID) async throws {
        try await store.update(caseID) { $0.outcome = nil }
    }

    // MARK: Following up

    /// The letter for the case's next step, for the person to read and change.
    /// With `isBlank`, an answer has only its greeting and its closing, for the person to write their own.
    public func draft(_ kind: CaseMail.Kind, for caseID: PrivacyCase.ID, answering mailID: CaseMail.ID? = nil, isBlank: Bool = false) async throws -> Draft {
        guard let item = try await store.privacyCase(caseID) else { throw RequestError.notFound }
        switch kind {
        case .reminder: return Draft(kind: kind, letter: writer.reminder(for: item, rules: rules, now: now()), recipient: item.company.email)
        case .finalNotice: return Draft(kind: kind, letter: writer.finalNotice(for: item, rules: rules, now: now()), recipient: item.company.email)
        case .answer:
            guard let mailID, let reply = item[mail: mailID] else { throw RequestError.notFound }
            let message = await contents(of: mailID, in: caseID)
            let address = message?.replyTo?.address ?? reply.from
            let canAnswer = EmailAddress.isValid(address) && address.range(of: "no-?_?reply|donotreply|nicht-?antworten", options: [.regularExpression, .caseInsensitive]) == nil
            return Draft(
                kind: kind, letter: writer.answer(to: reply, kind: isBlank ? .other : reply.replyKind ?? .other, in: item),
                answers: mailID, recipient: canAnswer ? address : item.company.email
            )
        case .request, .reply, .bounce: throw RequestError.notFound
        }
    }

    /// Sends a draft the person approved. Before a reminder or a final notice it searches the mailbox
    /// once more, and stops when the company has answered after all.
    public func approve(_ draft: Draft, for caseID: PrivacyCase.ID) async throws {
        if draft.kind == .reminder || draft.kind == .finalNotice {
            let before = try await store.privacyCase(caseID)?.mails.count
            let report = try await check(thorough: true)
            if let problem = report.problems.values.first { throw problem }
            guard try await store.privacyCase(caseID)?.mails.count == before else { throw RequestError.replyArrived }
        }
        guard let item = try await store.privacyCase(caseID) else { throw RequestError.notFound }
        let reply = draft.answers.flatMap { item[mail: $0] }
        try await enqueue(draft.letter, kind: draft.kind, to: draft.recipient, answering: reply, in: item)
    }

    /// Sends the mail that bounced to another address, and everything after it too.
    public func correctAddress(_ email: String, for caseID: PrivacyCase.ID, bounce bounceID: CaseMail.ID) async throws {
        guard EmailAddress.isValid(email) else { throw MailError.invalidAddress(email) }
        let date = now()
        guard let item = try await store.update(caseID, { item in
            item.company.email = email
            item[mail: bounceID]?.handledAt = date
        }) else { throw RequestError.notFound }
        guard let failed = item.mails.first(where: { $0.messageID == item[mail: bounceID]?.inReplyTo }),
              let text = await contents(of: failed.id, in: caseID)?.text else { throw RequestError.notFound }
        try await enqueue(Letter(subject: failed.subject, body: text), kind: failed.kind, to: email, in: item)
    }

    public func complaint(for caseID: PrivacyCase.ID, authority: String?) async throws -> Complaint {
        guard let item = try await store.privacyCase(caseID) else { throw RequestError.notFound }
        var texts: [CaseMail.ID: String] = [:]
        for mail in item.mails { texts[mail.id] = await contents(of: mail.id, in: caseID)?.text }
        return writer.complaint(for: item, authority: authority, texts: texts)
    }
}
