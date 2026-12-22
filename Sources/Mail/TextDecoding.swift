import Foundation

/// Turns the bytes of a mail into text, whatever its character set claims.
enum CharacterSetDecoder {
    static func decode(_ data: Data, charset: String?) -> String {
        switch (charset ?? "utf-8").lowercased().trimmingCharacters(in: .whitespaces) {
        case "iso-8859-1", "latin1", "windows-1252", "cp1252":
            return single(data, table: windows1252)
        case "iso-8859-15", "latin-9", "latin9":
            return single(data, table: latin9)
        case "utf-16", "utf-16le", "utf-16be":
            if let text = String(data: data, encoding: .utf16) { return text }
        case "iso-8859-2":
            if let text = String(data: data, encoding: .isoLatin2) { return text }
        case "windows-1250":
            if let text = String(data: data, encoding: .windowsCP1250) { return text }
        default: break
        }
        // Mail that names no character set, or a wrong one, is mostly UTF-8 or else Western European.
        return String(data: data, encoding: .utf8) ?? single(data, table: windows1252)
    }

    private static func single(_ data: Data, table: [UInt8: UInt32]) -> String {
        var scalars = String.UnicodeScalarView()
        for byte in data { scalars.append(Unicode.Scalar(table[byte] ?? UInt32(byte)) ?? "\u{FFFD}") }
        return String(scalars)
    }

    private static let windows1252: [UInt8: UInt32] = [
        0x80: 0x20AC, 0x82: 0x201A, 0x83: 0x0192, 0x84: 0x201E, 0x85: 0x2026, 0x86: 0x2020, 0x87: 0x2021,
        0x88: 0x02C6, 0x89: 0x2030, 0x8A: 0x0160, 0x8B: 0x2039, 0x8C: 0x0152, 0x8E: 0x017D, 0x91: 0x2018,
        0x92: 0x2019, 0x93: 0x201C, 0x94: 0x201D, 0x95: 0x2022, 0x96: 0x2013, 0x97: 0x2014, 0x98: 0x02DC,
        0x99: 0x2122, 0x9A: 0x0161, 0x9B: 0x203A, 0x9C: 0x0153, 0x9E: 0x017E, 0x9F: 0x0178,
    ]
    private static let latin9: [UInt8: UInt32] = [
        0xA4: 0x20AC, 0xA6: 0x0160, 0xA8: 0x0161, 0xB4: 0x017D, 0xB8: 0x017E, 0xBC: 0x0152, 0xBD: 0x0153, 0xBE: 0x0178,
    ]
}

enum QuotedPrintable {
    static func decode(_ data: Data, underscoreIsSpace: Bool = false) -> Data {
        let bytes = [UInt8](data)
        var result = Data(capacity: bytes.count)
        var index = 0
        while index < bytes.count {
            let byte = bytes[index]
            if byte == UInt8(ascii: "=") {
                if index + 2 < bytes.count, let high = hex(bytes[index + 1]), let low = hex(bytes[index + 2]) {
                    result.append(high << 4 | low)
                    index += 3
                    continue
                }
                // A soft line break: "=" and the line's end, with spaces some servers add between.
                var end = index + 1
                while end < bytes.count, bytes[end] == 0x20 || bytes[end] == 0x09 || bytes[end] == 0x0D { end += 1 }
                if end >= bytes.count || bytes[end] == 0x0A {
                    index = end + 1
                    continue
                }
            }
            result.append(underscoreIsSpace && byte == UInt8(ascii: "_") ? 0x20 : byte)
            index += 1
        }
        return result
    }

    /// Encodes text as lines of at most 76 characters.
    static func encode(_ text: String) -> String {
        var lines: [String] = []
        for line in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            var current = ""
            let bytes = Array(line.utf8)
            for (index, byte) in bytes.enumerated() {
                let isLast = index == bytes.count - 1
                let plain = (33...126).contains(byte) && byte != UInt8(ascii: "=")
                let space = (byte == 0x20 || byte == 0x09) && !isLast
                let token = plain || space ? String(UnicodeScalar(byte)) : String(format: "=%02X", byte)
                if current.utf8.count + token.utf8.count > 75 {
                    lines.append(current + "=")
                    current = ""
                }
                current += token
            }
            lines.append(current)
        }
        return lines.joined(separator: "\r\n")
    }

    private static func hex(_ byte: UInt8) -> UInt8? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): byte - UInt8(ascii: "0")
        case UInt8(ascii: "A")...UInt8(ascii: "F"): byte - UInt8(ascii: "A") + 10
        case UInt8(ascii: "a")...UInt8(ascii: "f"): byte - UInt8(ascii: "a") + 10
        default: nil
        }
    }
}

/// Encoded words in headers, such as `=?utf-8?Q?L=C3=B6schung?=` (RFC 2047).
public enum HeaderText {
    public static func decode(_ value: String) -> String {
        guard value.contains("=?") else { return value }
        var result = ""
        var rest = Substring(value)
        // Neighboring encoded words can split a character, so their bytes are joined before decoding.
        var pending = Data()
        var pendingCharset: String?

        func flush() {
            if !pending.isEmpty { result += CharacterSetDecoder.decode(pending, charset: pendingCharset) }
            pending = Data()
            pendingCharset = nil
        }

        while let start = rest.range(of: "=?") {
            let before = rest[..<start.lowerBound]
            let parts = rest[start.upperBound...].split(separator: "?", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count == 3, let end = parts[2].range(of: "?="), parts[1].count == 1 else {
                flush()
                result += rest[..<start.upperBound]
                rest = rest[start.upperBound...]
                continue
            }
            // Space between two encoded words isn't part of the text.
            if pending.isEmpty || !before.allSatisfy(\.isWhitespace) {
                flush()
                result += before
            }
            let charset = parts[0].split(separator: "*").first.map { $0.lowercased() }
            if charset != pendingCharset { flush() }
            pendingCharset = charset
            let text = String(parts[2][..<end.lowerBound])
            if parts[1].lowercased() == "b" {
                pending += Data(base64Encoded: text, options: .ignoreUnknownCharacters) ?? Data()
            } else {
                pending += QuotedPrintable.decode(Data(text.utf8), underscoreIsSpace: true)
            }
            rest = parts[2][end.upperBound...]
        }
        flush()
        return result + rest
    }

    /// Text for a header: as it is when it's plain, as encoded words when it isn't.
    static func encode(_ value: String) -> String {
        let clean = value.components(separatedBy: .newlines).joined(separator: " ")
        if clean.utf8.allSatisfy({ (32...126).contains($0) }), !clean.contains("=?") { return clean }
        var words: [String] = []
        var chunk = ""
        for character in clean {
            // 45 bytes are 60 characters of base64, which keeps a word under its limit of 75.
            if chunk.utf8.count + String(character).utf8.count > 45 {
                words.append(chunk)
                chunk = ""
            }
            chunk.append(character)
        }
        if !chunk.isEmpty { words.append(chunk) }
        return words.map { "=?utf-8?B?\(Data($0.utf8).base64EncodedString())?=" }.joined(separator: "\r\n ")
    }
}

/// Reads the text of an HTML mail. It shows what a person would read, not the layout.
enum HTMLText {
    static func plain(_ html: String) -> String {
        var text = html
        for pattern in ["(?is)<!--.*?-->", "(?is)<(script|style|head|title)\\b.*?</\\1\\s*>"] {
            text = text.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)<br\\s*/?>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)</(p|div|tr|li|h[1-6]|table|blockquote)\\s*>", with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: "(?i)<li\\b[^>]*>", with: "- ", options: .regularExpression)
        text = text.replacingOccurrences(of: "<[^>]*>", with: "", options: .regularExpression)
        text = entities(in: text)
        let lines = text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        return lines.joined(separator: "\n")
            .replacingOccurrences(of: "\n{3,}", with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The addresses links lead to, with what they show when that isn't an address.
    static func links(in html: String) -> [(address: String, label: String?)] {
        let link = #/<a\b[^>]*?\bhref\s*=\s*(?:"([^"]*)"|'([^']*)')[^>]*>(.*?)</a\s*>/#.ignoresCase().dotMatchesNewlines()
        return html.matches(of: link).map { match in
            let label = plain(String(match.output.3)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let address = entities(in: String(match.output.1 ?? match.output.2 ?? "")).trimmingCharacters(in: .whitespacesAndNewlines)
            return (address, label.isEmpty || label.contains("://") ? nil : label)
        }
    }

    private static let named: [String: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "auml": "ä", "ouml": "ö", "uuml": "ü",
        "Auml": "Ä", "Ouml": "Ö", "Uuml": "Ü", "szlig": "ß", "eacute": "é", "egrave": "è", "agrave": "à", "ccedil": "ç",
        "euro": "€", "copy": "©", "reg": "®", "ndash": "–", "mdash": "—", "hellip": "…", "lsquo": "‘", "rsquo": "’",
        "ldquo": "“", "rdquo": "”", "bdquo": "„", "bull": "•", "sect": "§",
    ]

    static func entities(in text: String) -> String {
        var result = ""
        var rest = Substring(text)
        while let start = rest.firstIndex(of: "&") {
            result += rest[..<start]
            let after = rest[rest.index(after: start)...]
            guard let end = after.prefix(12).firstIndex(of: ";") else {
                result.append("&")
                rest = after
                continue
            }
            let name = after[..<end]
            var decoded = named[String(name)]
            if name.hasPrefix("#") {
                let number = name.dropFirst()
                let code = number.first?.lowercased() == "x" ? UInt32(number.dropFirst(), radix: 16) : UInt32(number)
                decoded = code.flatMap(Unicode.Scalar.init).map(String.init)
            }
            result += decoded ?? "&\(name);"
            rest = after[after.index(after: end)...]
        }
        return result + rest
    }
}
