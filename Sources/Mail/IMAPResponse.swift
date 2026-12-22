import Foundation

/// A value in a server's response: `INBOX`, `"INBOX"`, `{5}…`, `(a b)` or `NIL`.
indirect enum IMAPValue: Hashable, Sendable {
    case atom(String)
    case string(Data)
    case list([IMAPValue])
    case none

    var text: String? {
        switch self {
        case .atom(let text): text
        case .string(let data): String(decoding: data, as: UTF8.self)
        case .list, .none: nil
        }
    }

    var data: Data? {
        switch self {
        case .atom(let text): Data(text.utf8)
        case .string(let data): data
        case .list, .none: nil
        }
    }

    var items: [IMAPValue]? {
        if case .list(let items) = self { items } else { nil }
    }
}

/// One response, as the text between its literals and the literals themselves.
struct IMAPRawResponse: Sendable {
    enum Segment: Sendable {
        case text(Data)
        case literal(Data)
    }

    var segments: [Segment]

    /// The response up to its first literal.
    var firstText: String {
        if case .text(let data)? = segments.first { String(decoding: data, as: UTF8.self) } else { "" }
    }

    /// The number of bytes that follow a line that ends in `{123}`.
    static func literalLength(at line: Data) -> Int? {
        guard line.last == UInt8(ascii: "}"), let open = line.lastIndex(of: UInt8(ascii: "{")) else { return nil }
        return Int(String(decoding: line[line.index(after: open)..<line.index(before: line.endIndex)], as: UTF8.self))
    }

    func values() throws -> [IMAPValue] {
        var parser = Parser(segments: segments)
        return try parser.values(until: nil)
    }

    private struct Parser {
        /// Literals become single marks between the bytes of the text.
        private enum Unit {
            case byte(UInt8)
            case literal(Data)
        }

        private var units: [Unit] = []
        private var index = 0
        private var depth = 0

        init(segments: [Segment]) {
            for segment in segments {
                switch segment {
                case .text(var data):
                    if IMAPRawResponse.literalLength(at: data) != nil, let open = data.lastIndex(of: UInt8(ascii: "{")) {
                        data = data[..<open]
                    }
                    units += data.map(Unit.byte)
                case .literal(let data): units.append(.literal(data))
                }
            }
        }

        mutating func values(until end: UInt8?) throws -> [IMAPValue] {
            var result: [IMAPValue] = []
            while index < units.count {
                switch units[index] {
                case .literal(let data):
                    result.append(.string(data))
                    index += 1
                case .byte(UInt8(ascii: " ")):
                    index += 1
                case .byte(let byte) where byte == end:
                    index += 1
                    return result
                case .byte(UInt8(ascii: "(")):
                    index += 1
                    depth += 1
                    guard depth < 50 else { throw MailError.unexpectedResponse("nested too deep") }
                    result.append(.list(try values(until: UInt8(ascii: ")"))))
                    depth -= 1
                case .byte(UInt8(ascii: "\"")):
                    index += 1
                    result.append(.string(try quoted()))
                case .byte:
                    result.append(atom())
                }
            }
            guard end == nil else { throw MailError.unexpectedResponse("unfinished list") }
            return result
        }

        private mutating func quoted() throws -> Data {
            var data = Data()
            while index < units.count, case .byte(let byte) = units[index] {
                index += 1
                if byte == UInt8(ascii: "\"") { return data }
                if byte == UInt8(ascii: "\\"), index < units.count, case .byte(let next) = units[index] {
                    data.append(next)
                    index += 1
                } else {
                    data.append(byte)
                }
            }
            throw MailError.unexpectedResponse("unfinished string")
        }

        /// A word. In `BODY[HEADER.FIELDS (FROM)]` the brackets belong to it, spaces included.
        private mutating func atom() -> IMAPValue {
            var bytes: [UInt8] = []
            var inBrackets = false
            while index < units.count, case .byte(let byte) = units[index] {
                if byte == UInt8(ascii: "[") { inBrackets = true }
                if !inBrackets, byte == UInt8(ascii: " ") || byte == UInt8(ascii: "(") || byte == UInt8(ascii: ")") { break }
                if byte == UInt8(ascii: "]") { inBrackets = false }
                bytes.append(byte)
                index += 1
            }
            if bytes.isEmpty { index += 1 }
            let text = String(decoding: bytes, as: UTF8.self)
            return text.uppercased() == "NIL" ? .none : .atom(text)
        }
    }
}

/// Folder names on the wire are in "modified UTF-7" (RFC 3501, 5.1.3): `Gel&APY-scht` is `Gelöscht`.
enum FolderName {
    static func decode(_ name: String) -> String {
        var result = ""
        var rest = Substring(name)
        while let start = rest.firstIndex(of: "&") {
            result += rest[..<start]
            let after = rest[rest.index(after: start)...]
            guard let end = after.firstIndex(of: "-") else { return name }
            let encoded = after[..<end]
            if encoded.isEmpty {
                result += "&"
            } else {
                var base64 = encoded.replacingOccurrences(of: ",", with: "/")
                while base64.count % 4 != 0 { base64 += "=" }
                guard let data = Data(base64Encoded: base64), data.count % 2 == 0 else { return name }
                let bytes = [UInt8](data)
                let units = stride(from: 0, to: bytes.count, by: 2).map { UInt16(bytes[$0]) << 8 | UInt16(bytes[$0 + 1]) }
                result += String(decoding: units, as: UTF16.self)
            }
            rest = after[after.index(after: end)...]
        }
        return result + rest
    }

    static func encode(_ name: String) -> String {
        var result = ""
        var pending: [UInt16] = []
        func flush() {
            guard !pending.isEmpty else { return }
            let bytes = pending.flatMap { [UInt8($0 >> 8), UInt8($0 & 0xFF)] }
            let base64 = Data(bytes).base64EncodedString()
                .replacingOccurrences(of: "/", with: ",").replacingOccurrences(of: "=", with: "")
            result += "&\(base64)-"
            pending = []
        }
        for scalar in name.unicodeScalars {
            if (0x20...0x7E).contains(scalar.value) {
                flush()
                result += scalar == "&" ? "&-" : String(scalar)
            } else {
                pending += Array(String(scalar).utf16)
            }
        }
        flush()
        return result
    }
}
