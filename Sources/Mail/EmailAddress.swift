import Foundation

/// A mail address with the name shown for it.
public struct EmailAddress: Hashable, Sendable {
    public var name: String?
    public var address: String

    public init(name: String? = nil, address: String) {
        self.name = name
        self.address = address
    }

    /// The part after the `@`, lowercased.
    public var domain: String {
        address.split(separator: "@").last.map { $0.lowercased() } ?? ""
    }

    /// Whether this is one plain address that is safe to put in a header or an SMTP command.
    public static func isValid(_ address: String) -> Bool {
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2, !parts[0].isEmpty, parts[1].contains("."), address.utf8.count <= 254 else { return false }
        let local = parts[0].unicodeScalars.allSatisfy { scalar in
            scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || "!#$%&'*+-/=?^_`{|}~.".unicodeScalars.contains(scalar))
        }
        let labels = parts[1].split(separator: ".", omittingEmptySubsequences: false)
        let domain = labels.allSatisfy { label in
            !label.isEmpty && !label.hasPrefix("-") && !label.hasSuffix("-") && label.unicodeScalars.allSatisfy {
                $0.isASCII && (CharacterSet.alphanumerics.contains($0) || $0 == "-")
            }
        }
        return local && domain
    }

    /// The addresses of a header such as `From` or `To`: names, quotes, comments and groups included.
    public static func list(from header: String) -> [EmailAddress] {
        var result: [EmailAddress] = []
        var text = ""
        var angle: String?
        var inQuotes = false, inAngle = false, escaped = false
        var depth = 0

        func finish() {
            let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if let angle, angle.contains("@") {
                result.append(.init(name: words.isEmpty ? nil : HeaderText.decode(words), address: angle.trimmingCharacters(in: .whitespaces)))
            } else if angle == nil, words.contains("@"), !words.contains(" ") {
                result.append(.init(address: words))
            }
            text = ""
            angle = nil
        }

        for character in header {
            if escaped {
                escaped = false
                if inAngle { angle?.append(character) } else if depth == 0 { text.append(character) }
                continue
            }
            switch character {
            case "\\" where inQuotes || depth > 0: escaped = true
            case "\"" where depth == 0: inQuotes.toggle()
            case _ where inQuotes: text.append(character)
            case "(" where !inAngle: depth += 1
            case ")" where depth > 0: depth -= 1
            case _ where depth > 0: break
            case "<": inAngle = true; angle = ""
            case ">": inAngle = false
            case _ where inAngle: angle?.append(character)
            case ",", ";": finish()
            case ":" where !text.contains("@"): text = ""
            default: text.append(character)
            }
        }
        finish()
        return result
    }
}
