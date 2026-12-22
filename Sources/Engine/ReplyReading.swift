import Foundation
import Model

/// What a reply says, read by a model or by a person.
public struct ReplyReading: Hashable, Sendable {
    public var kind: ReplyKind
    /// The sentence that says it, copied from the reply.
    public var quote: String?
    /// The words of the quote that matter most.
    public var highlight: String?

    public init(kind: ReplyKind, quote: String? = nil, highlight: String? = nil) {
        self.kind = kind
        self.quote = quote
        self.highlight = highlight
    }

    /// The quote and highlight only when the reply really says them: a model can make words up.
    func verified(in text: String) -> ReplyReading {
        var reading = ReplyReading(kind: kind)
        let quote = Self.oneLine(quote ?? "")
        guard (8...400).contains(quote.count), Self.oneLine(text).contains(quote) else { return reading }
        reading.quote = quote
        let highlight = Self.oneLine(highlight ?? "")
        if highlight.count >= 3, highlight.count < quote.count, quote.contains(highlight) { reading.highlight = highlight }
        return reading
    }

    /// The reply's first sentences after the greeting, for when no model picked a better one.
    static func opening(of text: String, limit: Int = 220) -> String? {
        let greeting = #"^(dear|hello|hi|hey|good (morning|day|afternoon)|guten (tag|morgen|abend)|hallo|liebe[r]?|sehr geehrte[r]?|moin|bonjour|hola|ciao)\b.{0,60}$"#
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let body = lines.drop { $0.isEmpty || $0.range(of: greeting, options: [.regularExpression, .caseInsensitive]) != nil }
        let joined = oneLine(body.joined(separator: " "))
        guard joined.count > limit else { return joined.isEmpty ? nil : joined }
        let start = joined.prefix(limit)
        if let end = start.lastIndex(where: { ".!?".contains($0) }), start.distance(from: start.startIndex, to: end) > 40 {
            return String(start[...end])
        }
        let words = start.lastIndex(of: " ").map { start[..<$0] } ?? start
        return words + "…"
    }

    private static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
