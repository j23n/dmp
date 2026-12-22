import Foundation

/// A mail read from its original bytes.
public struct MIMEMessage: Sendable {
    public struct Header: Hashable, Sendable {
        public var name: String
        public var value: String
    }

    public struct Attachment: Hashable, Sendable {
        public var filename: String
        public var type: String
        public var data: Data
    }

    /// One part of a mail: a text, a file, or a container of more parts.
    struct Part: Sendable {
        var headers: [Header]
        var type: String
        var parameters: [String: String]
        var body: Data
        var children: [Part]
    }

    public let headers: [Header]
    let root: Part

    /// How deep parts can be nested before the rest is left unread.
    private static let maximumDepth = 12

    public init(_ data: Data) {
        root = Self.part(data, depth: 0)
        headers = root.headers
    }

    // MARK: Headers

    /// The header's first value, unfolded but not decoded.
    public func header(_ name: String) -> String? {
        headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    public var subject: String { HeaderText.decode(header("Subject") ?? "") }
    public var from: EmailAddress? { EmailAddress.list(from: header("From") ?? "").first }
    public var to: [EmailAddress] { EmailAddress.list(from: header("To") ?? "") }
    public var replyTo: EmailAddress? { EmailAddress.list(from: header("Reply-To") ?? "").first }
    public var messageID: String? { Self.messageIDs(in: header("Message-ID") ?? "").first }
    public var date: Date? { header("Date").flatMap(MailDate.parse) }

    /// Every mail this one answers: `In-Reply-To` and `References`.
    public var answeredMessageIDs: Set<String> {
        Set(Self.messageIDs(in: header("In-Reply-To") ?? "") + Self.messageIDs(in: header("References") ?? ""))
    }

    /// The IDs between angle brackets, without them.
    public static func messageIDs(in value: String) -> [String] {
        var result: [String] = []
        var rest = Substring(value)
        while let start = rest.firstIndex(of: "<"), let end = rest[start...].firstIndex(of: ">") {
            let id = rest[rest.index(after: start)..<end].filter { !$0.isWhitespace }
            if !id.isEmpty { result.append(id) }
            rest = rest[rest.index(after: end)...]
        }
        return result
    }

    // MARK: What kind of mail it is

    /// Sent by a machine without a person reading ours: an out-of-office note or "we got your mail".
    public var isAutomaticReply: Bool {
        if let value = header("Auto-Submitted")?.lowercased(), value.hasPrefix("auto-replied") { return true }
        return header("X-Autoreply") != nil || header("X-Autorespond") != nil
    }

    /// A newsletter or another mail to many people.
    public var isBulk: Bool {
        if header("List-Unsubscribe") != nil || header("List-Id") != nil { return true }
        let precedence = header("Precedence")?.lowercased().trimmingCharacters(in: .whitespaces)
        return precedence == "bulk" || precedence == "list"
    }

    /// A mail server's notice that a mail couldn't be delivered.
    public var isDeliveryFailure: Bool {
        if root.type == "multipart/report" {
            guard root.parameters["report-type"]?.lowercased() == "delivery-status" else { return false }
            // A notice of a delay or a success has the same form.
            let status = allParts.first { $0.type == "message/delivery-status" }
            let text = status.map { String(decoding: $0.body, as: UTF8.self).lowercased() } ?? ""
            return text.isEmpty || text.range(of: "action:\\s*failed", options: .regularExpression) != nil
        }
        let sender = from?.address.lowercased() ?? ""
        return sender.hasPrefix("mailer-daemon@") || (sender.hasPrefix("postmaster@") && header("Auto-Submitted") != nil)
    }

    /// The mails a delivery failure is about: the IDs in the copy of the original it carries.
    public var undeliveredMessageIDs: Set<String> {
        var ids = answeredMessageIDs
        for part in allParts {
            switch part.type {
            case "message/rfc822", "message/global", "text/rfc822-headers", "message/rfc822-headers":
                ids.formUnion(MIMEMessage(part.body).messageID.map { [$0] } ?? [])
            default: break
            }
        }
        if let text = String(data: root.body, encoding: .utf8), root.children.isEmpty {
            // Older mail servers paste the original's headers into the text.
            for line in text.components(separatedBy: .newlines) where line.lowercased().hasPrefix("message-id:") {
                ids.formUnion(Self.messageIDs(in: line))
            }
        }
        return ids
    }

    // MARK: Contents

    private var allParts: [Part] {
        func walk(_ part: Part) -> [Part] { [part] + part.children.flatMap(walk) }
        return walk(root)
    }

    /// The mail's text: the plain version when there is one, otherwise what its HTML says.
    public var text: String {
        func text(of part: Part) -> String? {
            if part.type == "multipart/alternative" {
                let plain = part.children.first { $0.type == "text/plain" }.flatMap(text)
                if let plain, !plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return plain }
                return part.children.reversed().lazy.compactMap(text).first
            }
            if !part.children.isEmpty {
                let texts = part.children.compactMap(text)
                return texts.isEmpty ? nil : texts.joined(separator: "\n\n")
            }
            guard Self.filename(of: part) == nil else { return nil }
            switch part.type {
            case "text/plain": return CharacterSetDecoder.decode(part.body, charset: part.parameters["charset"])
            case "text/html": return HTMLText.plain(CharacterSetDecoder.decode(part.body, charset: part.parameters["charset"]))
            default: return nil
            }
        }
        return (text(of: root) ?? "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The mail's text without the quoted mail below it, which is what a person or the model reads.
    public var newText: String {
        let lines = text.components(separatedBy: "\n")
        let markers = [
            #"^-{2,}\s*(Original Message|Ursprüngliche Nachricht|Originalnachricht|Forwarded message).*"#,
            #"^(On|Am) .{5,200}(wrote|schrieb)\b.*:\s*$"#,
            #"^_{10,}\s*$"#,
        ]
        var kept: [String] = []
        for (index, line) in lines.enumerated() {
            // The line that introduces a quote is often wrapped.
            let joined = index + 1 < lines.count ? line + " " + lines[index + 1] : line
            let isMarker = markers.contains { pattern in
                [line, joined].contains { $0.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil }
            }
            if isMarker, kept.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { break }
            if !line.hasPrefix(">") { kept.append(line) }
        }
        let result = kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return result.isEmpty ? text : result
    }

    /// A link in the mail's text.
    public struct Link: Hashable, Sendable {
        public var url: URL
        /// What the mail shows for it, when that isn't the address itself.
        public var label: String?

        /// Made to confirm an address or a request, by its words.
        public var asksToConfirm: Bool {
            "\(url.absoluteString) \(label ?? "")".range(of: "confirm|verif|bestätig|bestaetig", options: [.regularExpression, .caseInsensitive]) != nil
        }
    }

    /// The links of the mail to websites, without the ones in the quoted mail.
    public var links: [Link] {
        var links: [Link] = []
        func add(_ address: String, _ label: String?) {
            guard let url = URL(string: address), ["https", "http"].contains(url.scheme?.lowercased()), url.host()?.isEmpty == false,
                  !links.contains(where: { $0.url == url }) else { return }
            links.append(Link(url: url, label: label))
        }
        // The HTML first: only there a link has a label.
        for part in allParts where part.type == "text/html" && Self.filename(of: part) == nil {
            for link in HTMLText.links(in: CharacterSetDecoder.decode(part.body, charset: part.parameters["charset"])) { add(link.address, link.label) }
        }
        for match in newText.matches(of: #/https?://[^\s<>"]+/#.ignoresCase()) {
            var address = String(match.output)
            while let last = address.last, ".,;:!?)]}'”’".contains(last) { address.removeLast() }
            add(address, nil)
        }
        return links
    }

    public var attachments: [Attachment] {
        allParts.compactMap { part in
            guard part.children.isEmpty, let filename = Self.filename(of: part) else { return nil }
            return Attachment(filename: filename, type: part.type, data: part.body)
        }
    }

    /// The mail this one forwards as an attachment.
    public var forwardedMessage: MIMEMessage? {
        allParts.first { $0.type == "message/rfc822" }.map { MIMEMessage($0.body) }
    }

    // MARK: Reading

    private static func filename(of part: Part) -> String? {
        let disposition = value(of: "Content-Disposition", in: part.headers).map(parameters)
        let name = disposition?.parameters["filename"] ?? part.parameters["name"]
        if let name, !name.isEmpty {
            // Only a name, never a path.
            return HeaderText.decode(name).components(separatedBy: CharacterSet(charactersIn: "/\\:")).last
        }
        return disposition?.value == "attachment" ? "attachment" : nil
    }

    private static func value(of name: String, in headers: [Header]) -> String? {
        headers.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    private static func part(_ data: Data, depth: Int, defaultType: String = "text/plain") -> Part {
        let (headers, body) = split(data)
        let content = value(of: "Content-Type", in: headers).map(parameters)
        let type = content.map { $0.value.contains("/") ? $0.value : defaultType } ?? defaultType
        let parameters = content?.parameters ?? [:]

        if type.hasPrefix("multipart/"), let boundary = parameters["boundary"], !boundary.isEmpty, depth < maximumDepth {
            let childType = type == "multipart/digest" ? "message/rfc822" : "text/plain"
            let children = sections(of: body, boundary: boundary).map { part($0, depth: depth + 1, defaultType: childType) }
            return Part(headers: headers, type: type, parameters: parameters, body: body, children: children)
        }

        let decoded: Data
        switch value(of: "Content-Transfer-Encoding", in: headers)?.lowercased().trimmingCharacters(in: .whitespaces) {
        case "base64": decoded = Data(base64Encoded: body, options: .ignoreUnknownCharacters) ?? body
        case "quoted-printable": decoded = QuotedPrintable.decode(body)
        default: decoded = body
        }
        return Part(headers: headers, type: type, parameters: parameters, body: decoded, children: [])
    }

    /// The headers, unfolded, and the bytes after the empty line that ends them.
    private static func split(_ data: Data) -> (headers: [Header], body: Data) {
        var headers: [Header] = []
        var index = data.startIndex
        while index < data.endIndex {
            let lineEnd = data[index...].firstIndex(of: 0x0A) ?? data.endIndex
            var line = data[index..<lineEnd]
            if line.last == 0x0D { line = line.dropLast() }
            index = lineEnd < data.endIndex ? data.index(after: lineEnd) : data.endIndex
            if line.isEmpty { break }
            let text = CharacterSetDecoder.decode(Data(line), charset: nil)
            if let first = text.first, first == " " || first == "\t", !headers.isEmpty {
                headers[headers.count - 1].value += " " + text.trimmingCharacters(in: .whitespaces)
            } else if let colon = text.firstIndex(of: ":") {
                headers.append(.init(
                    name: String(text[..<colon]).trimmingCharacters(in: .whitespaces),
                    value: String(text[text.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                ))
            }
        }
        return (headers, Data(data[index...]))
    }

    private static func sections(of body: Data, boundary: String) -> [Data] {
        let delimiter = Data("--\(boundary)".utf8)
        var sections: [Data] = []
        var start: Data.Index?
        var index = body.startIndex
        while index < body.endIndex {
            let lineEnd = body[index...].firstIndex(of: 0x0A) ?? body.endIndex
            let next = lineEnd < body.endIndex ? body.index(after: lineEnd) : body.endIndex
            let line = body[index..<lineEnd]
            if line.starts(with: delimiter) {
                let rest = String(decoding: line.dropFirst(delimiter.count), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                if rest.isEmpty || rest == "--" {
                    if let start {
                        // The line break before the delimiter belongs to it.
                        var end = index
                        if end > start, body[body.index(before: end)] == 0x0A { end = body.index(before: end) }
                        if end > start, body[body.index(before: end)] == 0x0D { end = body.index(before: end) }
                        sections.append(Data(body[start..<end]))
                    }
                    start = next
                    if rest == "--" { return sections }
                }
            }
            index = next
        }
        // A mail cut short has no closing delimiter.
        if let start, start < body.endIndex { sections.append(Data(body[start...])) }
        return sections
    }

    /// A header such as `text/plain; charset="utf-8"`: its value and parameters, names lowercased.
    /// Parameters split over several (`name*0=`, `name*1=`) or with a character set (`name*=`) are
    /// joined and decoded (RFC 2231).
    static func parameters(_ header: String) -> (value: String, parameters: [String: String]) {
        var pieces: [String] = [""]
        var inQuotes = false, escaped = false
        for character in header {
            if escaped { pieces[pieces.count - 1].append(character); escaped = false; continue }
            switch character {
            case "\\" where inQuotes: escaped = true
            case "\"": inQuotes.toggle()
            case ";" where !inQuotes: pieces.append("")
            default: pieces[pieces.count - 1].append(character)
            }
        }
        var plain: [String: String] = [:]
        var parts: [String: [(index: Int, text: String, encoded: Bool)]] = [:]
        for piece in pieces.dropFirst() {
            guard let equals = piece.firstIndex(of: "=") else { continue }
            let name = piece[..<equals].trimmingCharacters(in: .whitespaces).lowercased()
            let value = piece[piece.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            let segments = name.split(separator: "*", omittingEmptySubsequences: false)
            if segments.count == 1 {
                plain[name] = value
            } else {
                let encoded = segments.last == ""
                parts[String(segments[0]), default: []].append((Int(segments[1]) ?? 0, value, encoded))
            }
        }
        for (name, list) in parts {
            var charset: String?
            var bytes = Data()
            for (position, item) in list.sorted(by: { $0.index < $1.index }).enumerated() {
                var text = Substring(item.text)
                if position == 0, item.encoded {
                    let fields = item.text.split(separator: "'", maxSplits: 2, omittingEmptySubsequences: false)
                    if fields.count == 3 { charset = String(fields[0]); text = fields[2] }
                }
                bytes += item.encoded ? QuotedPrintable.decode(Data(text.replacingOccurrences(of: "%", with: "=").utf8)) : Data(text.utf8)
            }
            plain[name] = CharacterSetDecoder.decode(bytes, charset: charset)
        }
        return (pieces[0].trimmingCharacters(in: .whitespaces).lowercased(), plain)
    }
}

/// Dates in mail headers, such as `Tue, 22 Dec 2026 10:08:40 +0100`.
enum MailDate {
    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]

    static func parse(_ value: String) -> Date? {
        var text = value
        if let comment = text.firstIndex(of: "(") { text = String(text[..<comment]) }
        if let comma = text.firstIndex(of: ",") { text = String(text[text.index(after: comma)...]) }
        let parts = text.split(whereSeparator: \.isWhitespace)
        guard parts.count >= 4, let day = Int(parts[0]), let month = months.firstIndex(of: parts[1].prefix(3).lowercased()),
              var year = Int(parts[2]) else { return nil }
        if year < 50 { year += 2000 } else if year < 100 { year += 1900 }
        let time = parts[3].split(separator: ":").map { Int($0) ?? 0 }
        guard time.count >= 2 else { return nil }

        var offset = 0
        if parts.count > 4, let sign = parts[4].first, sign == "+" || sign == "-", let number = Int(parts[4].dropFirst()) {
            offset = (number / 100 * 60 + number % 100) * 60 * (sign == "-" ? -1 : 1)
        }
        var components = DateComponents()
        components.year = year
        components.month = month + 1
        components.day = day
        components.hour = time[0]
        components.minute = time[1]
        components.second = time.count > 2 ? time[2] : 0
        return utc.date(from: components)?.addingTimeInterval(-Double(offset))
    }

    /// In UTC, so a mail doesn't tell the person's time zone.
    static func format(_ date: Date) -> String {
        let parts = utc.dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday], from: date)
        let days = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        return String(
            format: "%@, %d %@ %04d %02d:%02d:%02d +0000",
            days[(parts.weekday ?? 1) - 1], parts.day ?? 1, months[(parts.month ?? 1) - 1].capitalized, parts.year ?? 1970,
            parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0
        )
    }

    /// A day as IMAP searches name it, such as `22-Dec-2026`.
    static func searchDay(_ date: Date) -> String {
        let parts = utc.dateComponents([.year, .month, .day], from: date)
        return "\(parts.day ?? 1)-\(months[(parts.month ?? 1) - 1].capitalized)-\(parts.year ?? 1970)"
    }

    /// A moment as `APPEND` takes it.
    static func internalDate(_ date: Date) -> String {
        let parts = utc.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(
            format: "%02d-%@-%04d %02d:%02d:%02d +0000",
            parts.day ?? 1, months[(parts.month ?? 1) - 1].capitalized, parts.year ?? 1970, parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0
        )
    }

    /// `22-Dec-2026 10:08:40 +0100`, the date a server received a mail.
    static func parseInternal(_ value: String) -> Date? {
        let parts = value.split(separator: " ")
        guard parts.count == 3 else { return nil }
        return parse(parts[0].replacingOccurrences(of: "-", with: " ") + " \(parts[1]) \(parts[2])")
    }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
        return calendar
    }()
}
