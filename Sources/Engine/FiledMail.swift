import Directory
import Foundation
import Mail
import Model

/// Finds the company behind a mail the person put in the watched folder.
public struct FiledMailReader: Sendable {
    public enum Result: Hashable, Sendable {
        case company(QueueItem)
        /// The sender isn't a company, such as a private mailbox. Carries the mail's subject.
        case unclear(subject: String)
    }

    public var builder: QueueBuilder
    /// The person's own addresses.
    public var ownAddresses: Set<String>

    public init(builder: QueueBuilder, ownAddresses: Set<String>) {
        self.builder = builder
        self.ownAddresses = Set(ownAddresses.map { $0.lowercased() })
    }

    public func read(_ data: Data, now: Date) -> Result {
        let message = MIMEMessage(data)
        guard let sender = company(behind: message) else { return .unclear(subject: message.subject) }

        // The address the company wrote to is the one it knows the person by.
        let original = message.forwardedMessage ?? message
        let recipients = (original.to + EmailAddress.list(from: original.header("Delivered-To") ?? "")).map(\.address)
        let known = recipients.filter { ownAddresses.contains($0.lowercased()) }
        var item = builder.item(
            forDomain: sender.domain, name: sender.name, source: .filedMail,
            accountEmails: Array(NSOrderedSet(array: known).array as? [String] ?? known), now: now
        )
        item.filedSubject = original.subject
        // Filing says "remove me". Where erasure can do harm, the person still has to choose.
        item.mark = item.isSensitive ? .undecided : .erase
        return .company(item)
    }

    private func company(behind message: MIMEMessage) -> EmailAddress? {
        guard let from = message.from else { return nil }
        if !ownAddresses.contains(from.address.lowercased()) { return usable(from) }
        if let forwarded = message.forwardedMessage?.from { return usable(forwarded) }
        return Self.senders(inForwardedText: message.text).lazy.compactMap(usable).first
    }

    private func usable(_ address: EmailAddress) -> EmailAddress? {
        guard EmailAddress.isValid(address.address), !ownAddresses.contains(address.address.lowercased()),
              !DomainName.isMailProvider(address.domain) else { return nil }
        return address
    }

    /// The `From:` lines a mail program puts above a forwarded mail, in the languages it may use.
    static func senders(inForwardedText text: String) -> [EmailAddress] {
        let labels = ["from", "von", "de", "da", "van", "od", "från", "fra"]
        return text.components(separatedBy: "\n").compactMap { line in
            let trimmed = line.trimmingCharacters(in: CharacterSet(charactersIn: "> *\t\r"))
            guard let colon = trimmed.firstIndex(of: ":"), labels.contains(trimmed[..<colon].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " *"))) else { return nil }
            let value = trimmed[trimmed.index(after: colon)...].replacingOccurrences(of: "mailto:", with: "").replacingOccurrences(of: "*", with: "")
            guard let match = value.firstMatch(of: /[A-Za-z0-9._%+-]+@(?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,}/) else { return nil }
            let name = value[..<match.range.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " <[(\"'"))
            return EmailAddress(name: name.isEmpty ? nil : name, address: String(match.0))
        }
    }
}
