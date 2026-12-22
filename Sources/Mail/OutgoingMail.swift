import Foundation

/// A mail to send: one plain-text letter to one address.
public struct OutgoingMail: Sendable, Hashable {
    public var from: EmailAddress
    public var to: String
    public var subject: String
    public var body: String
    /// Made before sending and stored with the case, so replies and the copy in the Sent folder can be
    /// found by it.
    public var messageID: String
    public var inReplyTo: String?
    public var references: [String]
    public var date: Date

    public init(
        from: EmailAddress,
        to: String,
        subject: String,
        body: String,
        messageID: String,
        inReplyTo: String? = nil,
        references: [String] = [],
        date: Date
    ) {
        self.from = from
        self.to = to
        self.subject = subject
        self.body = body
        self.messageID = messageID
        self.inReplyTo = inReplyTo
        self.references = references
        self.date = date
    }

    /// A new ID in the sender's own domain. It carries nothing about the person or the device.
    public static func newMessageID(for address: String) -> String {
        "\(UUID().uuidString.lowercased())@\(EmailAddress(address: address).domain)"
    }

    /// The mail as it's sent and saved.
    public func data() throws -> Data {
        guard EmailAddress.isValid(from.address) else { throw MailError.invalidAddress(from.address) }
        guard EmailAddress.isValid(to) else { throw MailError.invalidAddress(to) }
        var headers = ["From: \(sender)", "To: \(to)", "Subject: \(HeaderText.encode(subject))", "Date: \(MailDate.format(date))"]
        headers.append("Message-ID: <\(Self.clean(messageID))>")
        if let inReplyTo { headers.append("In-Reply-To: <\(Self.clean(inReplyTo))>") }
        // The thread's first mail and the latest ones: a long thread would make a header without end.
        let thread = references.count > 10 ? references.prefix(1) + references.suffix(9) : references[...]
        if !thread.isEmpty { headers.append("References: " + thread.map { "<\(Self.clean($0))>" }.joined(separator: "\r\n ")) }
        headers += ["MIME-Version: 1.0", "Content-Type: text/plain; charset=utf-8", "Content-Transfer-Encoding: quoted-printable"]
        return Data((headers.joined(separator: "\r\n") + "\r\n\r\n" + QuotedPrintable.encode(body) + "\r\n").utf8)
    }

    private var sender: String {
        guard let name = from.name, !name.isEmpty else { return from.address }
        let encoded = HeaderText.encode(name)
        if encoded.hasPrefix("=?") { return "\(encoded) <\(from.address)>" }
        let quoted = encoded.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(quoted)\" <\(from.address)>"
    }

    /// An ID from a received mail goes back into a header, so nothing that ends a line may stay in it.
    private static func clean(_ id: String) -> String {
        id.filter { !$0.isWhitespace && !$0.isNewline && $0 != "<" && $0 != ">" }
    }
}

public enum MailError: Error, Hashable, Sendable {
    case invalidAddress(String)
    /// The server closed the connection.
    case disconnected
    case timedOut
    case cannotConnect(String)
    /// The server refused the name or the password.
    case signInRefused(String)
    /// The server said no to a command.
    case refused(String)
    /// The server said something that doesn't follow the protocol.
    case unexpectedResponse(String)
    /// The server can't move mail, and the app never deletes any to imitate it.
    case moveUnsupported
    case noSuchFolder(String)
    /// The connection didn't become encrypted, so nothing was sent.
    case notEncrypted
    /// The device doesn't trust the server's certificate, such as one the server made itself.
    case untrustedCertificate
    /// The two sides didn't agree on encryption, mostly because the port expects the other kind.
    case encryptionFailed
}
