import Foundation

/// Reads the CSV export of a password manager or browser.
///
/// It keeps the site and the user name, since companies find an account by it. Passwords, notes and one-time codes are dropped while reading.
public enum PasswordExport {
    /// One company the person has a login with.
    public struct Account: Hashable, Sendable {
        public var domain: String
        public var emails: [String]
        /// The first user name that isn't a mail address.
        public var userName: String?
    }

    public enum ImportError: Error, Hashable {
        /// The file has no column with web addresses.
        case notAnExport
    }

    private static let addressColumns: Set<String> = [
        "url", "urls", "website", "web site", "login_uri", "uri", "login_url", "webseite", "adresse", "website address",
    ]
    private static let userColumns: Set<String> = [
        "username", "user name", "login_username", "user", "login", "email", "benutzername", "username2", "username3", "e-mail",
    ]

    /// The accounts, one per company, in the order of their domains.
    public static func accounts(from data: Data) throws -> [Account] {
        var text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) ?? String(data: data, encoding: .isoLatin1) ?? ""
        if text.first == "\u{FEFF}" { text.removeFirst() }
        let separator: Character = text.prefix { !$0.isNewline }.filter { $0 == ";" }.count > text.prefix { !$0.isNewline }.filter { $0 == "," }.count ? ";" : ","

        var header: [String]?
        var addressIndexes: [Int] = [], userIndexes: [Int] = []
        var found: [String: Account] = [:]
        CSV.read(text, separator: separator) { row in
            guard header != nil else {
                let names = row.map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                header = names
                addressIndexes = names.indices.filter { addressColumns.contains(names[$0]) }
                userIndexes = names.indices.filter { userColumns.contains(names[$0]) }
                return
            }
            // Some managers put several addresses in one field.
            let addresses = addressIndexes.filter(row.indices.contains).flatMap {
                row[$0].split(whereSeparator: { $0 == "," || $0.isNewline || $0 == " " }).map(String.init)
            }
            let users = userIndexes.filter(row.indices.contains).map { row[$0].trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            for domain in Set(addresses.compactMap(DomainName.registrable(ofAddress:))) {
                var account = found[domain] ?? Account(domain: domain, emails: [])
                for user in users {
                    if !looksLikeEmail(user) {
                        account.userName = account.userName ?? user
                    } else if !account.emails.contains(where: { $0.caseInsensitiveCompare(user) == .orderedSame }) {
                        account.emails.append(user)
                    }
                }
                found[domain] = account
            }
        }
        guard !addressIndexes.isEmpty else { throw ImportError.notAnExport }
        return found.values.sorted { $0.domain < $1.domain }
    }

    private static func looksLikeEmail(_ text: String) -> Bool {
        text.range(of: #"^[^\s@]+@[^\s@]+\.[^\s@]{2,}$"#, options: .regularExpression) != nil
    }
}

/// Reads comma-separated values (RFC 4180): quoted fields can hold separators, quotes and line breaks.
enum CSV {
    static func read(_ text: String, separator: Character, row handle: ([String]) -> Void) {
        var row: [String] = []
        var field = ""
        var inQuotes = false
        var index = text.startIndex

        func endRow() {
            row.append(field)
            field = ""
            if row.contains(where: { !$0.isEmpty }) { handle(row) }
            row = []
        }

        while index < text.endIndex {
            let character = text[index]
            index = text.index(after: index)
            if inQuotes {
                if character != "\"" {
                    field.append(character)
                } else if index < text.endIndex, text[index] == "\"" {
                    field.append("\"")
                    index = text.index(after: index)
                } else {
                    inQuotes = false
                }
            } else if character == "\"" {
                inQuotes = true
            } else if character == separator {
                row.append(field)
                field = ""
            } else if character.isNewline {
                endRow()
            } else {
                field.append(character)
            }
        }
        if !field.isEmpty || !row.isEmpty { endRow() }
    }
}
