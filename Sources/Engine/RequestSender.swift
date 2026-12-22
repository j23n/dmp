import Directory
import Foundation
import Mail
import Model

/// The address a request names, and the mailbox and address it goes out from.
///
/// Every request uses the address its company knows. The default address only fills in when nothing
/// names another one.
public struct RequestSender: Hashable, Sendable {
    /// An address the person can choose for a company.
    public struct Option: Hashable, Identifiable, Sendable {
        public enum Origin: Hashable, Sendable {
            /// The company's own mail arrived there.
            case filedMail
            case savedLogin
            case standard
            /// The person typed it.
            case typed
        }

        public var address: String
        public var origin: Origin
        public var id: String { address.lowercased() }
    }

    /// The mailbox that sends the request and gets the reply.
    public var account: MailAccount
    /// The address the request goes out from: `named`, or the mailbox's own when it can't send as that.
    public var address: String
    /// The address the company knows the person by.
    public var named: String
    /// Every address the letter lists, so the company finds all of the person's accounts.
    public var listed: [String]

    /// The sender address to save with a case, or nil when it's the mailbox's own.
    public var alias: String? { Self.same(address, account.address) ? nil : address }

    /// The addresses to choose from, the ones the company knows first.
    public static func options(for item: QueueItem, accounts: [MailAccount], settings: AppSettings) -> [Option] {
        var options: [Option] = []
        func add(_ address: String?, _ origin: Option.Origin) {
            guard let address, EmailAddress.isValid(address), !options.contains(where: { same($0.address, address) }) else { return }
            options.append(Option(address: address, origin: origin))
        }
        add(item.deliveredTo, .filedMail)
        for address in item.accountEmails { add(address, item.source == .filedMail ? .filedMail : .savedLogin) }
        add(settings.defaultAddress ?? accounts.first?.address, .standard)
        for account in accounts { add(account.address, .standard) }
        add(item.chosenAddress, .typed)
        return options
    }

    /// Nil without a mailbox.
    public init?(for item: QueueItem, accounts: [MailAccount], settings: AppSettings) {
        guard let first = accounts.first else { return nil }
        let standard = settings.defaultAddress.flatMap { EmailAddress.isValid($0) ? $0 : nil } ?? first.address
        let named = Self.options(for: item, accounts: accounts, settings: settings).first {
            item.chosenAddress == nil || Self.same($0.address, item.chosenAddress ?? "")
        }?.address ?? standard

        // The mailbox that got the company's mail, the one with this address, or one that can send as it.
        let found = item.deliveredTo.map { Self.same($0, named) } == true ? accounts.first { $0.id == item.mailboxID } : nil
        let able = found ?? accounts.first { Self.same($0.address, named) } ?? accounts.first { Self.canSend(as: named, from: $0) }
        account = able ?? accounts.first { Self.same($0.address, standard) } ?? first
        address = able == nil ? account.address : named
        self.named = named
        var listed = [named]
        if item.chosenAddress == nil {
            for address in item.accountEmails where !listed.contains(where: { Self.same($0, address) }) { listed.append(address) }
        }
        self.listed = listed
    }

    /// Whether mail can go out from this address, and an answer to it comes back.
    ///
    /// An address of another mail provider can't belong to the mailbox. One with the person's own domain
    /// is taken for an alias, since that's what such domains are for.
    static func canSend(as address: String, from account: MailAccount) -> Bool {
        let wanted = EmailAddress(address: address), own = EmailAddress(address: account.address)
        func base(_ address: EmailAddress) -> String { address.address.lowercased().prefix { $0 != "+" && $0 != "@" } + "@" + address.domain }
        if base(wanted) == base(own) { return true }
        guard let provider = MailProvider.of(address) else { return !DomainName.isMailProvider(wanted.domain) }
        // Gmail and Google Mail are one mailbox; the others let an account have more addresses.
        return provider.id != "gmail" && provider == MailProvider.of(account.address)
    }

    private static func same(_ left: String, _ right: String) -> Bool { left.caseInsensitiveCompare(right) == .orderedSame }
}
