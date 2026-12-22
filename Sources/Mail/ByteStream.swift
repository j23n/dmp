import Foundation

/// A connection that bytes go in and out of. The mail protocols are written against it, so they run the
/// same over Apple's networking in the app and over a plain socket in the tests.
public protocol ByteStream: Sendable {
    /// The next bytes, or empty when the other side closed the connection.
    func read() async throws -> Data
    func write(_ data: Data) async throws
    func close() async
}

/// Opens connections to mail servers.
public protocol ByteStreamOpener: Sendable {
    /// For `startTLS`, the stream is already encrypted when this returns, and the server's greeting has
    /// been read.
    func open(host: String, port: Int, security: MailSecurity) async throws -> any ByteStream
}

public enum MailSecurity: Sendable {
    case tls
    /// Starts in plain text and upgrades to TLS before anything else is said.
    case startTLS(MailService)
}

/// The two kinds of mail server.
public enum MailService: Sendable {
    case imap
    case smtp

    /// The usual port, which any server can differ from.
    public func standardPort(startTLS: Bool) -> Int {
        switch self {
        case .imap: startTLS ? 143 : 993
        case .smtp: startTLS ? 587 : 465
        }
    }
}

/// Reads lines and counted bytes from a stream.
struct StreamReader {
    let stream: any ByteStream
    private var buffer = Data()
    /// More than any line of a well-behaved server, so a broken one can't fill the memory.
    private static let longestLine = 1 << 20

    init(stream: any ByteStream) { self.stream = stream }

    /// The next line, without its line break.
    mutating func line() async throws -> Data {
        var searched = buffer.startIndex
        while true {
            if let end = buffer[searched...].firstIndex(of: 0x0A) {
                var line = buffer[buffer.startIndex..<end]
                if line.last == 0x0D { line = line.dropLast() }
                buffer = Data(buffer[buffer.index(after: end)...])
                return Data(line)
            }
            guard buffer.count < Self.longestLine else { throw MailError.unexpectedResponse("line too long") }
            searched = buffer.endIndex
            try await fill()
        }
    }

    mutating func bytes(_ count: Int) async throws -> Data {
        while buffer.count < count { try await fill() }
        let result = Data(buffer.prefix(count))
        buffer = Data(buffer.dropFirst(count))
        return result
    }

    private mutating func fill() async throws {
        let data = try await stream.read()
        guard !data.isEmpty else { throw MailError.disconnected }
        buffer.append(data)
    }
}
