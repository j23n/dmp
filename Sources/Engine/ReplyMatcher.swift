import Foundation
import Mail
import Model

/// Decides which case a mail belongs to.
public enum ReplyMatcher {
    public struct Match: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            case reply
            /// A delivery failure of the mail with this ID.
            case bounce(of: String)
        }

        public var caseID: PrivacyCase.ID
        public var kind: Kind
        /// False when only the sender's domain speaks for it: the person decides then.
        public var isCertain: Bool
    }

    /// Whether the headers alone make a mail worth reading.
    static func isCandidate(_ header: MIMEMessage, for watches: [CaseWatch]) -> Bool {
        let id = identifier(of: header)
        let sender = header.from?.address.lowercased() ?? ""
        return watches.contains { watch in
            guard !watch.knownMessageIDs.contains(id), !watch.ownAddresses.contains(sender) else { return false }
            if isTied(header, to: watch) { return true }
            if sender.hasPrefix("mailer-daemon@") || sender.hasPrefix("postmaster@") { return true }
            return comes(header, from: watch) && !header.isBulk
        }
    }

    /// The case a whole mail belongs to, or nil.
    public static func match(_ message: MIMEMessage, among watches: [CaseWatch]) -> Match? {
        let id = identifier(of: message)
        let sender = message.from?.address.lowercased() ?? ""
        let open = watches.filter { !$0.knownMessageIDs.contains(id) && !$0.ownAddresses.contains(sender) }

        if message.isDeliveryFailure {
            let failed = message.undeliveredMessageIDs
            for watch in open {
                if let original = watch.sentMessageIDs.intersection(failed).first {
                    return Match(caseID: watch.caseID, kind: .bounce(of: original), isCertain: true)
                }
            }
            return nil
        }
        // An answer names the mail it answers, or carries the reference from the subject.
        if let watch = open.first(where: { isTied(message, to: $0) }) {
            return Match(caseID: watch.caseID, kind: .reply, isCertain: true)
        }
        if let watch = open.first(where: { message.text.localizedCaseInsensitiveContains($0.reference) }), comes(message, from: watch) {
            return Match(caseID: watch.caseID, kind: .reply, isCertain: true)
        }
        // A company also sends receipts and offers, so mail that only shares the domain is a guess. The
        // latest request is the likeliest one it's about.
        guard !message.isBulk else { return nil }
        let guess = open.filter { comes(message, from: $0) && (message.date ?? .distantFuture) >= $0.since }.max { $0.since < $1.since }
        return guess.map { Match(caseID: $0.caseID, kind: .reply, isCertain: false) }
    }

    private static func isTied(_ message: MIMEMessage, to watch: CaseWatch) -> Bool {
        !watch.sentMessageIDs.isDisjoint(with: message.answeredMessageIDs)
            || message.subject.localizedCaseInsensitiveContains(watch.reference)
    }

    private static func comes(_ message: MIMEMessage, from watch: CaseWatch) -> Bool {
        guard let domain = message.from?.domain, !domain.isEmpty else { return false }
        return watch.domains.contains { domain == $0 || domain.hasSuffix(".\($0)") }
    }

    /// The mail's `Message-ID`, or one made from its headers for the rare mail without.
    public static func identifier(of message: MIMEMessage) -> String {
        if let id = message.messageID { return id }
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in ["Date", "From", "Subject", "Received"].map({ message.header($0) ?? "" }).joined(separator: "\n").utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3
        }
        return "missing-id-\(String(hash, radix: 16))"
    }
}
