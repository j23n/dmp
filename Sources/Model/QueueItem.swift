import Foundation

/// A company in the removal queue: found, but nothing is sent to it until the person approves.
public struct QueueItem: Codable, Identifiable, Hashable, Sendable {
    /// What the person wants from the company.
    public enum Mark: String, Codable, CaseIterable, Sendable {
        case undecided
        case erase
        case access
        case keep

        /// The right a request for this mark invokes, or nil when there is no request.
        public var right: PrivacyRight? {
            switch self {
            case .erase: .erasure
            case .access: .access
            case .undecided, .keep: nil
            }
        }
    }

    /// How the company got into the queue.
    public enum Source: String, Codable, Sendable {
        case passwordExport
        case filedMail
        case directory
        case starterList
        case manual
    }

    public var id: UUID
    public var companyName: String
    public var domain: String
    /// The privacy contact, or nil while it isn't known.
    public var contactEmail: String?
    /// The page of the company's website the contact was found on.
    public var contactPage: URL?
    /// The company's own form, when it takes requests only there.
    public var webForm: URL?
    public var directoryID: String?
    public var source: Source
    /// The addresses the person used with this company, when the source knows them.
    public var accountEmails: [String]
    /// The address the company's own mail arrived at, such as an alias. Mail to it reaches the mailbox
    /// `mailboxID`, so a request can go out from it and the reply is still found.
    public var deliveredTo: String?
    /// The mailbox the company's mail was found in.
    public var mailboxID: UUID?
    /// The address the person picked for this request, instead of the one the app found.
    public var chosenAddress: String?
    public var customerNumber: String?
    /// The language the company asks for, when the directory knows it.
    public var language: LetterLanguage?
    public var mark: Mark
    /// Banks, insurers, public bodies and running contracts, where erasure can do harm. These start as
    /// `keep` and are named again before anything is sent.
    public var isSensitive: Bool
    /// The subject of the mail the person filed, so they recognize why the company is here.
    public var filedSubject: String?
    public var addedAt: Date

    public init(
        id: UUID = UUID(),
        companyName: String,
        domain: String,
        contactEmail: String? = nil,
        contactPage: URL? = nil,
        webForm: URL? = nil,
        directoryID: String? = nil,
        source: Source,
        accountEmails: [String] = [],
        deliveredTo: String? = nil,
        mailboxID: UUID? = nil,
        chosenAddress: String? = nil,
        customerNumber: String? = nil,
        language: LetterLanguage? = nil,
        mark: Mark = .undecided,
        isSensitive: Bool = false,
        filedSubject: String? = nil,
        addedAt: Date
    ) {
        self.id = id
        self.companyName = companyName
        self.domain = domain
        self.contactEmail = contactEmail
        self.contactPage = contactPage
        self.webForm = webForm
        self.directoryID = directoryID
        self.source = source
        self.accountEmails = accountEmails
        self.deliveredTo = deliveredTo
        self.mailboxID = mailboxID
        self.chosenAddress = chosenAddress
        self.customerNumber = customerNumber
        self.language = language
        self.mark = mark
        self.isSensitive = isSensitive
        self.filedSubject = filedSubject
        self.addedAt = addedAt
    }

    /// Whether a request can go out: the person chose one, and there is an address to send it to.
    public var isReadyToSend: Bool {
        mark.right != nil && !(contactEmail ?? "").isEmpty
    }
}

/// A mail in the watched folder whose company the app can't tell. It stays listed until the person
/// names the company or ignores the mail.
public struct UnclearMail: Codable, Identifiable, Hashable, Sendable {
    public var id: UUID
    public var subject: String
    /// The address the mail arrived at, when the mail says so.
    public var deliveredTo: String?
    public var mailboxID: UUID

    public init(id: UUID = UUID(), subject: String, deliveredTo: String?, mailboxID: UUID) {
        self.id = id
        self.subject = subject
        self.deliveredTo = deliveredTo
        self.mailboxID = mailboxID
    }
}
