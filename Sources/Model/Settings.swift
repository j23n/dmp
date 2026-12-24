import Foundation

/// What the person set up once.
public struct AppSettings: Codable, Hashable, Sendable {
    public var fullName: String
    /// Every address the person has used for accounts.
    public var emails: [String]
    /// The address a request names when neither a mail nor a saved login does. Nil means the first
    /// mailbox's own.
    public var defaultAddress: String?
    /// The country whose authority a complaint goes to, and whose branch of a company is preferred.
    public var countryCode: String
    /// The language of letters to companies that don't ask for one.
    public var letterLanguage: LetterLanguage
    /// Whether Apple's on-device model labels replies.
    public var labelsRepliesOnDevice: Bool
    /// The data protection authority a complaint goes to, once the person picked one.
    public var authorityID: String?
    /// Whether the app tells the person about replies and deadlines.
    public var sendsNotifications: Bool
    /// The mailboxes that were disconnected, by address in lowercase. Their cases stay and name them, so one
    /// that is connected again gets its old ID.
    public var formerMailboxes: [String: UUID]?

    public init(
        fullName: String = "",
        emails: [String] = [],
        defaultAddress: String? = nil,
        countryCode: String = "de",
        letterLanguage: LetterLanguage = .english,
        labelsRepliesOnDevice: Bool = true,
        authorityID: String? = nil,
        sendsNotifications: Bool = false,
        formerMailboxes: [String: UUID]? = nil
    ) {
        self.fullName = fullName
        self.emails = emails
        self.defaultAddress = defaultAddress
        self.countryCode = countryCode
        self.letterLanguage = letterLanguage
        self.labelsRepliesOnDevice = labelsRepliesOnDevice
        self.authorityID = authorityID
        self.sendsNotifications = sendsNotifications
        self.formerMailboxes = formerMailboxes
    }
}

/// How far a folder has been read. Message numbers (UIDs) only mean something together with the
/// folder's validity number: when that changes, the folder is read again.
public struct FolderCursor: Codable, Hashable, Sendable {
    public var validity: UInt32
    /// The first message number not read yet.
    public var next: UInt32

    public init(validity: UInt32, next: UInt32) {
        self.validity = validity
        self.next = next
    }
}

/// A connected mailbox. Its password is in the keychain, never here.
public struct MailAccount: Codable, Identifiable, Hashable, Sendable {
    public enum Security: String, Codable, Sendable {
        /// Encrypted from the first byte.
        case tls
        /// Starts in plain text and upgrades before anything private is sent.
        case startTLS
    }

    public struct Server: Codable, Hashable, Sendable {
        public var host: String
        public var port: Int
        public var security: Security
        public var username: String

        public init(host: String, port: Int, security: Security, username: String) {
            self.host = host
            self.port = port
            self.security = security
            self.username = username
        }
    }

    public var id: UUID
    public var address: String
    public var incoming: Server
    public var outgoing: Server
    /// Whether the provider files sent mail itself. Otherwise the app puts a copy in the Sent folder.
    public var savesSentMail: Bool
    /// The folder whose mail puts companies in the removal queue, or nil while it's off.
    public var watchedFolder: String?
    /// The folder request mail is moved to, or nil: the mailbox stays as it is unless the person opts
    /// in.
    public var filingFolder: String?
    /// Mail whose copy is saved and that still has to be moved to `filingFolder`.
    public var pendingFiling: Set<String>
    /// How far each folder has been searched for replies.
    public var replyCursors: [String: FolderCursor]
    /// How far the watched folder has been read.
    public var watchedCursor: FolderCursor?
    public var lastCheckedAt: Date?

    public init(
        id: UUID = UUID(),
        address: String,
        incoming: Server,
        outgoing: Server,
        savesSentMail: Bool,
        watchedFolder: String? = nil,
        filingFolder: String? = nil,
        pendingFiling: Set<String> = [],
        replyCursors: [String: FolderCursor] = [:],
        watchedCursor: FolderCursor? = nil,
        lastCheckedAt: Date? = nil
    ) {
        self.id = id
        self.address = address
        self.incoming = incoming
        self.outgoing = outgoing
        self.savesSentMail = savesSentMail
        self.watchedFolder = watchedFolder
        self.filingFolder = filingFolder
        self.pendingFiling = pendingFiling
        self.replyCursors = replyCursors
        self.watchedCursor = watchedCursor
        self.lastCheckedAt = lastCheckedAt
    }
}
