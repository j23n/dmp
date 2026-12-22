import Foundation

/// A folder of a mailbox.
public struct MailFolder: Hashable, Sendable {
    /// What a folder is for, as the server tells it (RFC 6154).
    public enum Role: String, Sendable {
        case all = "\\All"
        case archive = "\\Archive"
        case drafts = "\\Drafts"
        case junk = "\\Junk"
        case sent = "\\Sent"
        case trash = "\\Trash"
    }

    /// The name as people read it, with the folders it's in: `Archive/2026`.
    public var name: String
    public var delimiter: String?
    public var role: Role?
    /// Whether it can hold mail, not only other folders.
    public var isSelectable: Bool

    public init(name: String, delimiter: String? = "/", role: Role? = nil, isSelectable: Bool = true) {
        self.name = name
        self.delimiter = delimiter
        self.role = role
        self.isSelectable = isSelectable
    }

    public var isInbox: Bool { name.uppercased() == "INBOX" }

    /// Where a folder of this name can be, the plain name first. Some servers only allow folders below
    /// others: Proton Mail Bridge below `Folders`, some below the inbox.
    static func places(for name: String, among folders: [MailFolder]) -> [String] {
        let parents = folders.filter { folder in
            let isTop = folder.delimiter.map { !folder.name.contains($0) } ?? true
            return isTop && folder.name != "[Gmail]" && (!folder.isSelectable || folder.isInbox || folder.name == "Folders")
        }
        let rank = { (folder: MailFolder) in folder.name == "Folders" ? 0 : folder.isInbox ? 2 : folder.name == "Labels" ? 3 : 1 }
        let prefixes = parents.sorted { rank($0) < rank($1) }.map { $0.name + ($0.delimiter ?? "/") }
        return [name] + (prefixes.contains { name.hasPrefix($0) } ? [] : prefixes.map { $0 + name })
    }

    /// The name without the parent folder a server insists on.
    public static func plainName(_ name: String) -> String {
        for prefix in ["Folders/", "Labels/", "INBOX/", "INBOX."] where name.hasPrefix(prefix) && name.count > prefix.count {
            return String(name.dropFirst(prefix.count))
        }
        return name
    }
}

/// An open folder.
public struct FolderStatus: Hashable, Sendable {
    public var validity: UInt32
    /// The number the next new mail gets.
    public var next: UInt32
    public var count: Int
}

/// Talks IMAP (RFC 3501) to a mail provider: enough to find request mail, read it, file a copy of sent
/// mail and, when the person opted in, move it.
///
/// It never marks mail as read, since it reads with `BODY.PEEK` in folders opened read-only, and it has
/// no command that deletes mail.
public actor IMAPClient {
    private var reader: StreamReader
    private let stream: any ByteStream
    private var tagNumber = 0
    private var capabilities: Set<String> = []

    public init(stream: any ByteStream) {
        self.stream = stream
        reader = StreamReader(stream: stream)
    }

    // MARK: Session

    /// Reads the greeting and signs in. After an upgrade to TLS the server doesn't greet again.
    public func signIn(username: String, password: String, expectsGreeting: Bool = true) async throws {
        if expectsGreeting {
            let greeting = try await nextResponse().firstText.uppercased()
            guard greeting.hasPrefix("* OK") || greeting.hasPrefix("* PREAUTH") else {
                throw MailError.cannotConnect(greeting)
            }
        }
        try await readCapabilities()
        do {
            if capabilities.contains("AUTH=PLAIN") {
                // Base64 carries any password as it is, umlauts and quotes included.
                let token = Data("\0\(username)\0\(password)".utf8).base64EncodedString()
                try await command([.text("AUTHENTICATE PLAIN")], continuation: token)
            } else {
                try await command([.text("LOGIN "), .string(username), .text(" "), .string(password)])
            }
        } catch MailError.refused(let reason) {
            throw MailError.signInRefused(reason)
        }
        // What a server can do is often told only after signing in.
        try await readCapabilities()
    }

    public func signOut() async {
        _ = try? await command([.text("LOGOUT")])
        await stream.close()
    }

    private func readCapabilities() async throws {
        let responses = try await command([.text("CAPABILITY")])
        for response in responses {
            let words = response.firstText.uppercased().split(separator: " ")
            if words.count > 1, words[1] == "CAPABILITY" { capabilities = Set(words.dropFirst(2).map(String.init)) }
        }
    }

    public var canMove: Bool { capabilities.contains("MOVE") }

    // MARK: Folders

    public func folders() async throws -> [MailFolder] {
        let responses = try await command([.text("LIST \"\" \"*\"")])
        return try responses.compactMap { response in
            let values = try response.values()
            guard values.count >= 5, values[1].text?.uppercased() == "LIST", let attributes = values[2].items?.compactMap(\.text),
                  let name = values[4].text else { return nil }
            let lowered = Set(attributes.map { $0.lowercased() })
            let role = [MailFolder.Role.all, .archive, .drafts, .junk, .sent, .trash].first { lowered.contains($0.rawValue.lowercased()) }
            return MailFolder(
                name: FolderName.decode(name),
                delimiter: values[3].text,
                role: role,
                isSelectable: !lowered.contains("\\noselect") && !lowered.contains("\\nonexistent")
            )
        }
    }

    public func createFolder(_ name: String) async throws {
        try await command([.text("CREATE "), .folder(name)])
        // Many mail programs only show subscribed folders.
        _ = try? await command([.text("SUBSCRIBE "), .folder(name)])
    }

    /// The full name of the folder with this name. It's created when it isn't there, below another folder
    /// if the server insists.
    public func folder(named name: String) async throws -> String {
        let folders = try await folders()
        let places = MailFolder.places(for: name, among: folders)
        if let place = places.first(where: { place in folders.contains { $0.name == place && $0.isSelectable } }) { return place }
        var refusal: MailError?
        for place in places {
            do {
                try await createFolder(place)
                return place
            } catch MailError.refused(let reason) {
                refusal = refusal ?? .refused(reason)
            }
        }
        throw refusal ?? .noSuchFolder(name)
    }

    /// Opens a folder without the right to change anything in it.
    public func examine(_ folder: String) async throws -> FolderStatus {
        try await open("EXAMINE ", folder)
    }

    private func open(_ verb: String, _ folder: String) async throws -> FolderStatus {
        let responses: [IMAPRawResponse]
        do {
            responses = try await command([.text(verb), .folder(folder)])
        } catch MailError.refused {
            throw MailError.noSuchFolder(folder)
        }
        var status = FolderStatus(validity: 0, next: 0, count: 0)
        for response in responses {
            let text = response.firstText.uppercased()
            status.validity = Self.number(after: "[UIDVALIDITY ", in: text) ?? status.validity
            status.next = Self.number(after: "[UIDNEXT ", in: text) ?? status.next
            let words = text.split(separator: " ")
            if words.count >= 3, words[2] == "EXISTS" { status.count = Int(words[1]) ?? 0 }
        }
        return status
    }

    private static func number(after prefix: String, in text: String) -> UInt32? {
        guard let start = text.range(of: prefix)?.upperBound else { return nil }
        return UInt32(text[start...].prefix { $0.isNumber })
    }

    // MARK: Mail

    /// The numbers of the open folder's mails that match, in order.
    public func search(_ criteria: SearchCriteria) async throws -> [UInt32] {
        let responses = try await command([.text("UID SEARCH ")] + criteria.pieces)
        var result: [UInt32] = []
        for response in responses {
            let words = response.firstText.split(separator: " ")
            if words.count >= 2, words[1].uppercased() == "SEARCH" { result += words.dropFirst(2).compactMap { UInt32($0) } }
        }
        return result.sorted()
    }

    /// The headers of the open folder's mails with these numbers.
    public func headers(of numbers: [UInt32]) async throws -> [UInt32: Data] {
        var result: [UInt32: Data] = [:]
        for start in stride(from: 0, to: numbers.count, by: 100) {
            let set = numbers[start..<min(start + 100, numbers.count)].map(String.init).joined(separator: ",")
            for (number, mail) in try await fetch(set, "BODY.PEEK[HEADER]") { result[number] = mail }
        }
        return result
    }

    /// The complete original of one mail in the open folder.
    public func message(_ number: UInt32) async throws -> Data? {
        try await fetch(String(number), "BODY.PEEK[]")[number]
    }

    private func fetch(_ set: String, _ item: String) async throws -> [UInt32: Data] {
        let responses = try await command([.text("UID FETCH \(set) (UID \(item))")])
        var result: [UInt32: Data] = [:]
        for response in responses {
            let values = try response.values()
            guard values.count >= 4, values[2].text?.uppercased() == "FETCH", let items = values[3].items else { continue }
            var number: UInt32?
            var body: Data?
            for index in stride(from: 0, to: items.count - 1, by: 2) {
                let name = items[index].text?.uppercased() ?? ""
                if name == "UID" { number = items[index + 1].text.flatMap { UInt32($0) } }
                if name.hasPrefix("BODY[") { body = items[index + 1].data }
            }
            if let number, let body { result[number] = body }
        }
        return result
    }

    /// Adds a mail to a folder, as read.
    public func append(_ message: Data, to folder: String, date: Date, flags: String = "(\\Seen)") async throws {
        try await command([.text("APPEND "), .folder(folder), .text(" \(flags) \"\(MailDate.internalDate(date))\" "), .literal(message)])
    }

    /// Moves mails of `folder` to another folder. Without the server's own `MOVE` it does nothing: the
    /// usual substitute copies a mail and deletes the original.
    public func move(messageIDs: Set<String>, from folder: String, to target: String) async throws {
        guard canMove else { throw MailError.moveUnsupported }
        guard !messageIDs.isEmpty else { return }
        _ = try await open("SELECT ", folder)
        for id in messageIDs.sorted() {
            for number in try await search(.header("Message-ID", id)) {
                // Servers match parts of a header, so the ID is compared before anything moves.
                guard let header = try await fetch(String(number), "BODY.PEEK[HEADER]")[number],
                      MIMEMessage(header).messageID == id else { continue }
                try await command([.text("UID MOVE \(number) "), .folder(target)])
            }
        }
    }

    // MARK: Commands

    /// A part of a command. Text that comes from outside is never put into a command as it is.
    public enum Piece: Sendable {
        case text(String)
        /// Sent in quotes, or as a literal when quotes can't hold it.
        case string(String)
        case folder(String)
        case literal(Data)
    }

    /// Sends a command and returns the server's responses to it.
    @discardableResult
    private func command(_ pieces: [Piece], continuation: String? = nil) async throws -> [IMAPRawResponse] {
        tagNumber += 1
        let tag = "a\(tagNumber)"
        // What is sent between the server's go-aheads: a literal waits for one.
        var chunks = [Data("\(tag) ".utf8)]
        func add(_ data: Data) { chunks[chunks.count - 1] += data }
        func addLiteral(_ data: Data) {
            add(Data("{\(data.count)}\r\n".utf8))
            chunks.append(data)
        }
        for piece in pieces {
            switch piece {
            case .text(let text): add(Data(text.utf8))
            case .folder(let name): add(Self.quoted(FolderName.encode(name)))
            case .string(let text) where text.utf8.allSatisfy({ (32...126).contains($0) }): add(Self.quoted(text))
            case .string(let text): addLiteral(Data(text.utf8))
            case .literal(let data): addLiteral(data)
            }
        }
        add(Data("\r\n".utf8))
        if let continuation { chunks.append(Data("\(continuation)\r\n".utf8)) }

        var responses: [IMAPRawResponse] = []
        for (index, chunk) in chunks.enumerated() {
            if index > 0 {
                while true {
                    let response = try await nextResponse()
                    if response.firstText.hasPrefix("+") { break }
                    if try Self.ends(tag, response) { throw MailError.unexpectedResponse(response.firstText) }
                    responses.append(response)
                }
            }
            try await stream.write(chunk)
        }
        while true {
            let response = try await nextResponse()
            if try Self.ends(tag, response) { return responses }
            responses.append(response)
        }
    }

    /// Whether this response ends the command; throws when it says the command failed.
    private static func ends(_ tag: String, _ response: IMAPRawResponse) throws -> Bool {
        let text = response.firstText
        guard text.hasPrefix("\(tag) ") else { return false }
        let status = text.dropFirst(tag.count + 1)
        if status.uppercased().hasPrefix("OK") { return true }
        throw MailError.refused(String(status))
    }

    private static func quoted(_ text: String) -> Data {
        let escaped = text.filter { $0 != "\r" && $0 != "\n" && $0 != "\r\n" }
            .replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return Data("\"\(escaped)\"".utf8)
    }

    private func nextResponse() async throws -> IMAPRawResponse {
        var segments: [IMAPRawResponse.Segment] = []
        while true {
            // The reader is taken out while it waits, since an actor's state can't be changed in place
            // across a suspension.
            var current = reader
            let line = try await current.line()
            segments.append(.text(line))
            guard let length = IMAPRawResponse.literalLength(at: line) else {
                reader = current
                return IMAPRawResponse(segments: segments)
            }
            guard length <= Self.largestMail else { throw MailError.unexpectedResponse("mail too large") }
            segments.append(.literal(try await current.bytes(length)))
            reader = current
        }
    }

    private static let largestMail = 100 << 20
}

/// What to look for in a folder.
public indirect enum SearchCriteria: Sendable {
    case all
    /// Received on this day or later.
    case since(Date)
    case from(String)
    case subject(String)
    case header(String, String)
    /// Anywhere in the mail.
    case text(String)
    /// Numbered this or higher.
    case numbered(from: UInt32)
    /// Not a mail that is still being written.
    case notDraft
    case and([SearchCriteria])
    case or(SearchCriteria, SearchCriteria)

    public static func any(_ list: [SearchCriteria]) -> SearchCriteria {
        guard let first = list.first else { return .all }
        // Halves, so many criteria don't nest too deep for the server.
        guard list.count > 1 else { return first }
        let middle = list.count / 2
        return .or(any(Array(list[..<middle])), any(Array(list[middle...])))
    }

    var pieces: [IMAPClient.Piece] {
        switch self {
        case .all: [.text("ALL")]
        case .since(let date): [.text("SINCE \(MailDate.searchDay(date))")]
        case .from(let text): [.text("FROM "), .string(text)]
        case .subject(let text): [.text("SUBJECT "), .string(text)]
        case .header(let name, let value): [.text("HEADER \(name) "), .string(value)]
        case .text(let text): [.text("TEXT "), .string(text)]
        case .numbered(let number): [.text("UID \(number):*")]
        case .notDraft: [.text("UNDRAFT")]
        case .and(let list): [.text("(")] + list.map(\.pieces).joined(separator: [.text(" ")]) + [.text(")")]
        case .or(let left, let right): [.text("OR ")] + left.pieces + [.text(" ")] + right.pieces
        }
    }
}
