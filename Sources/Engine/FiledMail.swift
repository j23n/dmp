import Directory
import Foundation
import Mail
import Model

/// Finds the company behind a mail the person put in the watched folder.
public struct FiledMailReader: Sendable {
    public enum Result: Hashable, Sendable {
        case company(QueueItem)
        /// The sender isn't a company, such as a private mailbox. Carries the mail's subject and the
        /// address it arrived at.
        case unclear(subject: String, deliveredTo: String?)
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
        guard let sender = company(behind: message) else { return unclear(message) }

        // The address the company wrote to is the one it knows the person by, often an alias.
        let address = recipient(of: message, from: sender)
        var item = builder.item(
            forDomain: sender.domain, name: sender.name, source: .filedMail, accountEmails: address.map { [$0] } ?? [], now: now
        )
        // A forwarded mail may have arrived in another mailbox, so it doesn't show where this one gets mail.
        if !isForwarded(message) { item.deliveredTo = address }
        item.filedSubject = (message.forwardedMessage ?? message).subject
        // Filing says "remove me". Where erasure can do harm, the person still has to choose.
        item.mark = item.isSensitive ? .undecided : .erase
        return .company(item)
    }

    private func unclear(_ message: MIMEMessage) -> Result {
        let address = isForwarded(message) ? nil : message.from.flatMap { recipient(of: message, from: $0) }
        return .unclear(subject: message.subject, deliveredTo: address)
    }

    /// Whether the person sent the mail to themselves, with the company's mail inside.
    private func isForwarded(_ message: MIMEMessage) -> Bool {
        message.from.map { ownAddresses.contains($0.address.lowercased()) } ?? false
    }

    /// The address of the person that the company wrote to. Nil when the mail doesn't say for sure.
    private func recipient(of message: MIMEMessage, from sender: EmailAddress) -> String? {
        let addressed: [String], delivered: [String]
        if let original = isForwarded(message) ? message.forwardedMessage : message {
            addressed = (original.to + EmailAddress.list(from: original.header("Cc") ?? "")).map(\.address)
            // What mail servers note down, which helps when a mail went out to hidden recipients.
            delivered = ["X-Original-To", "Envelope-To", "Delivered-To"].flatMap { EmailAddress.list(from: original.header($0) ?? "") }.map(\.address)
        } else {
            (addressed, delivered) = (Self.recipients(inForwardedText: message.text), [])
        }
        func isPersonal(_ address: String) -> Bool {
            EmailAddress.isValid(address) && DomainName.registrable(EmailAddress(address: address).domain) != DomainName.registrable(sender.domain)
        }
        let candidates = addressed.filter(isPersonal)
        if let own = candidates.first(where: { ownAddresses.contains($0.lowercased()) }) { return own }
        if Set(candidates.map { $0.lowercased() }).count == 1 { return candidates.first }
        let known = Set(delivered.map { $0.lowercased() })
        if !candidates.isEmpty { return candidates.first { known.contains($0.lowercased()) } }
        return delivered.first(where: isPersonal)
    }

    private func company(behind message: MIMEMessage) -> EmailAddress? {
        guard let from = message.from else { return nil }
        if !isForwarded(message) { return usable(from) }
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
        let lines = text.components(separatedBy: "\n")
        return lines.compactMap { line in
            guard let value = Self.value(of: senderLabels, in: line), let match = value.firstMatch(of: address) else { return nil }
            let name = value[..<match.range.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: " <[(\"'"))
            return EmailAddress(name: name.isEmpty ? nil : name, address: String(match.0))
        }
    }

    /// The addresses in the `To:` line of the first forwarded mail, which stands close below its `From:`.
    static func recipients(inForwardedText text: String) -> [String] {
        let lines = text.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { value(of: senderLabels, in: $0)?.contains(address) == true }) else { return [] }
        let line = lines[start...].prefix(8).lazy.compactMap { value(of: ["to", "an", "à", "a", "para", "aan", "do", "till", "til"], in: $0) }.first
        return line?.matches(of: address).map { String($0.0) } ?? []
    }

    private static let senderLabels = ["from", "von", "de", "da", "van", "od", "från", "fra"]
    private static var address: Regex<Substring> { /[A-Za-z0-9._%+-]+@(?:[A-Za-z0-9-]+\.)+[A-Za-z]{2,}/ }

    /// What follows one of these labels, when the line starts with it.
    private static func value(of labels: [String], in line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: CharacterSet(charactersIn: "> *\t\r"))
        guard let colon = trimmed.firstIndex(of: ":"), labels.contains(trimmed[..<colon].lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " *"))) else { return nil }
        return trimmed[trimmed.index(after: colon)...].replacingOccurrences(of: "mailto:", with: "").replacingOccurrences(of: "*", with: "")
    }
}
