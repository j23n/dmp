import Foundation

/// The kinds of reply a company sends, which decide the next step.
public enum ReplyKind: String, Codable, CaseIterable, Sendable {
    /// Erasure confirmed, or the data delivered.
    case confirmed
    /// An automatic "we got your message". The deadline keeps running.
    case acknowledgement
    /// Asks for an ID copy or more details.
    case asksForIdentity
    /// Asks to open a link, which shows that the address and the request are the person's.
    case asksToConfirm
    /// Points to a form or a self-service page.
    case pointsToForm
    /// Announces that it needs more time.
    case announcesExtension
    /// Refuses, or erases only part.
    case refuses
    /// None of these.
    case other
}

/// One mail of a case. The complete original is saved next to the case as an `.eml` file.
public struct CaseMail: Codable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case request
        case reminder
        case finalNotice
        /// The person's answer to a reply.
        case answer
        /// Mail from the company.
        case reply
        /// The mail server's notice that a mail couldn't be delivered.
        case bounce
    }

    public enum Delivery: String, Codable, Sendable {
        /// Approved, not handed to the mail server yet.
        case queued
        /// Handing over began and didn't report back. It may have gone out, so it's never sent again
        /// without asking.
        case sending
        case sent
        case failed
        case received
    }

    public enum Labeler: String, Codable, Sendable {
        case person
        case model
        /// A fact in the mail's headers, such as `Auto-Submitted`.
        case rule
    }

    public var id: UUID
    public var kind: Kind
    public var delivery: Delivery
    /// The mail's own `Message-ID`, without angle brackets. It stays the same when the mail moves.
    public var messageID: String
    /// The `Message-ID` this mail answers or, for a bounce, the one that couldn't be delivered.
    public var inReplyTo: String?
    public var from: String
    public var to: String
    public var subject: String
    /// When it was sent or received.
    public var date: Date
    /// The company's mail was found by its domain only: the person confirms it belongs here.
    public var needsConfirmation: Bool
    /// The mail provider put it in the spam folder.
    public var foundInSpam: Bool
    public var replyKind: ReplyKind?
    public var labeledBy: Labeler?
    /// The sentence of a reply that says what the company wants, word for word.
    public var quote: String?
    /// The part of `quote` that matters most.
    public var highlight: String?
    /// When the person dealt with this reply, by answering or by saying nothing is needed.
    public var handledAt: Date?
    /// Why sending failed.
    public var failure: String?

    public init(
        id: UUID = UUID(),
        kind: Kind,
        delivery: Delivery,
        messageID: String,
        inReplyTo: String? = nil,
        from: String,
        to: String,
        subject: String,
        date: Date,
        needsConfirmation: Bool = false,
        foundInSpam: Bool = false,
        replyKind: ReplyKind? = nil,
        labeledBy: Labeler? = nil,
        quote: String? = nil,
        highlight: String? = nil,
        handledAt: Date? = nil,
        failure: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.delivery = delivery
        self.messageID = messageID
        self.inReplyTo = inReplyTo
        self.from = from
        self.to = to
        self.subject = subject
        self.date = date
        self.needsConfirmation = needsConfirmation
        self.foundInSpam = foundInSpam
        self.replyKind = replyKind
        self.labeledBy = labeledBy
        self.quote = quote
        self.highlight = highlight
        self.handledAt = handledAt
        self.failure = failure
    }

    public var isOutgoing: Bool {
        switch kind {
        case .request, .reminder, .finalNotice, .answer: true
        case .reply, .bounce: false
        }
    }
}

/// Something the person noted by hand, such as a letter or a call the mailbox doesn't show.
public struct CaseNote: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var date: Date
    public var text: String
    /// Whether a photo is saved with the case (`LibraryStore.photoURL`).
    public var hasPhoto: Bool

    public init(id: UUID = UUID(), date: Date, text: String, hasPhoto: Bool = false) {
        self.id = id
        self.date = date
        self.text = text
        self.hasPhoto = hasPhoto
    }
}

/// How a case ended.
public struct CaseOutcome: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case erased
        case dataReceived
        /// The company refused, and the person accepted that.
        case refusalAccepted
        case complaintFiled
        case withdrawn
    }

    public var kind: Kind
    public var date: Date
    /// Whether the person marked it by hand, for an answer that never reached the mailbox.
    public var note: String?

    public init(kind: Kind, date: Date, note: String? = nil) {
        self.kind = kind
        self.date = date
        self.note = note
    }
}

/// One request to one company, from the approved letter to its outcome.
public struct PrivacyCase: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    /// A short code in every subject, so a reply is found even when it starts a new thread.
    public var reference: String
    public var company: CompanyContact
    public var right: PrivacyRight
    public var language: LetterLanguage
    public var requester: Requester
    /// The mailbox the request goes out from, and where replies are looked for.
    public var mailboxID: UUID
    /// The address the case's mail goes out from when it isn't the mailbox's own, such as an alias.
    public var senderAddress: String?
    public var createdAt: Date
    public var mails: [CaseMail]
    /// Months the company added to its deadline: at most two (Article 12(3) GDPR).
    public var extensionMonths: Int
    /// More time the person gave the company, beyond what it has by law.
    public var graceUntil: Date?
    /// What the person noted by hand.
    public var notes: [CaseNote]
    /// The queue entry it came from, until the request is out: then an unsent request can go back.
    public var queueItem: QueueItem?
    public var outcome: CaseOutcome?
    /// The last time the whole mailbox was searched for this case.
    public var lastCheckedAt: Date?
    /// Mail from the company that the person said is about something else.
    public var dismissedMessageIDs: Set<String>

    public init(
        id: UUID = UUID(),
        reference: String,
        company: CompanyContact,
        right: PrivacyRight,
        language: LetterLanguage,
        requester: Requester,
        mailboxID: UUID,
        senderAddress: String? = nil,
        createdAt: Date,
        mails: [CaseMail] = [],
        extensionMonths: Int = 0,
        graceUntil: Date? = nil,
        notes: [CaseNote] = [],
        queueItem: QueueItem? = nil,
        outcome: CaseOutcome? = nil,
        lastCheckedAt: Date? = nil,
        dismissedMessageIDs: Set<String> = []
    ) {
        self.id = id
        self.reference = reference
        self.company = company
        self.right = right
        self.language = language
        self.requester = requester
        self.mailboxID = mailboxID
        self.senderAddress = senderAddress
        self.createdAt = createdAt
        self.mails = mails
        self.extensionMonths = extensionMonths
        self.graceUntil = graceUntil
        self.notes = notes
        self.queueItem = queueItem
        self.outcome = outcome
        self.lastCheckedAt = lastCheckedAt
        self.dismissedMessageIDs = dismissedMessageIDs
    }

    public var isOpen: Bool { outcome == nil }

    /// The request that reached the company, whose date starts the deadline. One that bounced never
    /// arrived, so the request sent to the corrected address counts instead.
    public var deliveredRequest: CaseMail? {
        let bounced = Set(mails.filter { $0.kind == .bounce }.compactMap(\.inReplyTo))
        return mails.first { $0.kind == .request && $0.delivery == .sent && !bounced.contains($0.messageID) }
    }

    public var sentMessageIDs: Set<String> {
        Set(mails.filter { $0.isOutgoing && $0.delivery != .queued }.map(\.messageID))
    }

    public func lastSent(_ kind: CaseMail.Kind) -> CaseMail? {
        mails.last { $0.kind == kind && $0.delivery == .sent }
    }

    /// Marks a reply as dealt with, and with it what the company wrote before: its latest word counts.
    /// A mail that says none of the usual things settles only itself.
    public mutating func settle(_ id: CaseMail.ID, at date: Date) {
        guard let index = mails.firstIndex(where: { $0.id == id }) else { return }
        mails[index].handledAt = date
        guard let kind = mails[index].replyKind, kind != .other, kind != .acknowledgement else { return }
        for earlier in mails[..<index].indices where mails[earlier].kind == .reply && !mails[earlier].needsConfirmation && mails[earlier].handledAt == nil {
            mails[earlier].handledAt = date
        }
    }

    public subscript(mail id: CaseMail.ID) -> CaseMail? {
        get { mails.first { $0.id == id } }
        set {
            guard let index = mails.firstIndex(where: { $0.id == id }) else { return }
            if let newValue { mails[index] = newValue } else { mails.remove(at: index) }
        }
    }
}

/// Makes the short codes that go into subjects.
public enum CaseReference {
    /// No vowels, so no words, and none of the letters and digits people mix up.
    static let alphabet = Array("BCDFGHJKLMNPQRSTVWXZ23456789")
    public static let prefix = "PR-"
    public static let length = 7

    public static func make(using generator: inout some RandomNumberGenerator) -> String {
        prefix + String((0..<length).map { _ in alphabet[Int.random(in: 0..<alphabet.count, using: &generator)] })
    }

    public static func make() -> String {
        var generator = SystemRandomNumberGenerator()
        return make(using: &generator)
    }
}
