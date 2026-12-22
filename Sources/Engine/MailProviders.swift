import Foundation
import Model

/// The server settings of common mail providers, so most people only type an address and a password.
public struct MailProvider: Hashable, Identifiable, Sendable {
    /// How a person gets the password this app needs.
    public enum PasswordKind: Hashable, Sendable {
        /// The account's normal password.
        case account
        /// One made for this app in the provider's settings.
        case appPassword(URL?)
        /// The provider wants its own sign-in page, which the app doesn't have yet.
        case unsupported
    }

    public var id: String
    public var name: String
    public var domains: [String]
    var imapHost: String
    var smtpHost: String
    var smtpPort: Int
    var smtpSecurity: MailAccount.Security
    var savesSentMail: Bool
    public var password: PasswordKind
    /// Whether IMAP has to be switched on in the provider's settings first.
    public var needsIMAPSwitch: Bool

    init(
        _ id: String, _ name: String, _ domains: [String], imap: String, smtp: String, port: Int = 465,
        security: MailAccount.Security = .tls, savesSentMail: Bool = false, password: PasswordKind = .account, needsIMAPSwitch: Bool = false
    ) {
        self.id = id
        self.name = name
        self.domains = domains
        imapHost = imap
        smtpHost = smtp
        smtpPort = port
        smtpSecurity = security
        self.savesSentMail = savesSentMail
        self.password = password
        self.needsIMAPSwitch = needsIMAPSwitch
    }

    public func account(for address: String) -> MailAccount {
        MailAccount(
            address: address,
            incoming: .init(host: imapHost, port: 993, security: .tls, username: address),
            outgoing: .init(host: smtpHost, port: smtpPort, security: smtpSecurity, username: address),
            savesSentMail: savesSentMail
        )
    }

    public static let all: [MailProvider] = [
        .init("icloud", "iCloud Mail", ["icloud.com", "me.com", "mac.com"], imap: "imap.mail.me.com", smtp: "smtp.mail.me.com", port: 587,
              security: .startTLS, password: .appPassword(URL(string: "https://account.apple.com"))),
        .init("gmail", "Gmail", ["gmail.com", "googlemail.com"], imap: "imap.gmail.com", smtp: "smtp.gmail.com", savesSentMail: true,
              password: .appPassword(URL(string: "https://myaccount.google.com/apppasswords"))),
        .init("gmx", "GMX", ["gmx.de", "gmx.net", "gmx.at", "gmx.ch"], imap: "imap.gmx.net", smtp: "mail.gmx.net", needsIMAPSwitch: true),
        .init("webde", "WEB.DE", ["web.de"], imap: "imap.web.de", smtp: "smtp.web.de", needsIMAPSwitch: true),
        .init("telekom", "T-Online", ["t-online.de", "magenta.de"], imap: "secureimap.t-online.de", smtp: "securesmtp.t-online.de",
              password: .appPassword(nil)),
        .init("freenet", "freenet", ["freenet.de"], imap: "mx.freenet.de", smtp: "mx.freenet.de", needsIMAPSwitch: true),
        .init("posteo", "Posteo", ["posteo.de", "posteo.net"], imap: "posteo.de", smtp: "posteo.de"),
        .init("mailboxorg", "mailbox.org", ["mailbox.org"], imap: "imap.mailbox.org", smtp: "smtp.mailbox.org"),
        .init("fastmail", "Fastmail", ["fastmail.com"], imap: "imap.fastmail.com", smtp: "smtp.fastmail.com", password: .appPassword(nil)),
        .init("outlook", "Outlook.com", ["outlook.com", "outlook.de", "hotmail.com", "hotmail.de", "live.com", "live.de", "msn.com"],
              imap: "outlook.office365.com", smtp: "smtp-mail.outlook.com", port: 587, security: .startTLS, savesSentMail: true, password: .unsupported),
    ]

    /// The provider of an address, or nil: then the person enters the servers.
    public static func of(_ address: String) -> MailProvider? {
        guard let domain = address.split(separator: "@").last?.lowercased() else { return nil }
        return all.first { $0.domains.contains(domain) }
    }
}
