import Foundation
import Mail
import Model

/// What to look for in a mailbox on behalf of one open case.
public struct CaseWatch: Hashable, Sendable {
    public var caseID: PrivacyCase.ID
    public var reference: String
    /// The mails the person sent, which replies and delivery failures point to.
    public var sentMessageIDs: Set<String>
    /// The domains the company writes from.
    public var domains: Set<String>
    /// The addresses requests went to, which a delivery failure names.
    public var recipients: Set<String>
    /// The person's own addresses. What they write to the company themselves is no reply.
    public var ownAddresses: Set<String>
    public var since: Date
    /// Mail that is saved already or was dismissed.
    public var knownMessageIDs: Set<String>

    /// Nil until something went out: before that there is nothing to look for.
    public init?(_ item: PrivacyCase, mailbox: String? = nil) {
        let sent = item.mails.filter { $0.isOutgoing && ($0.delivery == .sent || $0.delivery == .sending) }
        guard let first = sent.map(\.date).min() else { return nil }
        caseID = item.id
        reference = item.reference
        sentMessageIDs = Set(sent.map(\.messageID))
        domains = item.company.mailDomains
        recipients = Set(sent.map { $0.to.lowercased() })
        // Someone who tries the app out sends a request to themselves, and then their mail is the reply.
        ownAddresses = Set((sent.map(\.from) + [mailbox].compactMap(\.self)).map { $0.lowercased() }).subtracting(recipients)
        since = first
        knownMessageIDs = Set(item.mails.map(\.messageID)).union(item.dismissedMessageIDs)
    }
}

/// A mail found in a mailbox, whole.
public struct FoundMail: Sendable {
    public var data: Data
    public var isSpam: Bool

    public init(data: Data, isSpam: Bool = false) {
        self.data = data
        self.isSpam = isSpam
    }
}

/// A way to reach a mailbox: IMAP and SMTP today, a provider's own interface later.
public protocol MailConnector: Sendable {
    /// Signs in for reading and for sending, and changes nothing.
    func verify() async throws
    func folders() async throws -> [MailFolder]
    /// The full name of the folder with this name, which is created when it isn't there.
    func folder(named name: String) async throws -> String

    /// Finds mail that may belong to the watched cases, in every folder: archived, spam and trash
    /// included. With cursors, only what is new since then.
    func findMail(for watches: [CaseWatch], cursors: [String: FolderCursor]) async throws -> (mails: [FoundMail], cursors: [String: FolderCursor])

    /// The mails in the watched folder that are new since the cursor.
    func filedMail(in folder: String, after cursor: FolderCursor?) async throws -> (mails: [Data], cursor: FolderCursor)

    /// Moves mails from the inbox to a folder.
    func file(messageIDs: Set<String>, into folder: String) async throws

    /// Opens a connection to send one or more mails with.
    func openOutbox() async throws -> any Outbox
}

public protocol Outbox: Sendable {
    /// - Parameter willTransmit: Called before the mail's text goes out. An error after that can mean
    ///   that the mail was sent all the same.
    func send(_ message: Data, from sender: String, to recipient: String, date: Date, willTransmit: @escaping @Sendable () async throws -> Void) async throws
    func close() async
}
