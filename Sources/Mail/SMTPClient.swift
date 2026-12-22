import Foundation

/// Sends mail over SMTP (RFC 5321).
public actor SMTPClient {
    private var reader: StreamReader
    private let stream: any ByteStream
    private var features: [String] = []

    public init(stream: any ByteStream) {
        self.stream = stream
        reader = StreamReader(stream: stream)
    }

    /// Greets the server and signs in. After an upgrade to TLS the server doesn't greet again.
    public func signIn(username: String, password: String, expectsGreeting: Bool) async throws {
        if expectsGreeting {
            let greeting = try await reply()
            guard greeting.code == 220 else { throw MailError.cannotConnect(greeting.text) }
        }
        let hello = try await command(Self.hello)
        guard hello.code == 250 else { throw MailError.refused(hello.text) }
        features = hello.lines.dropFirst().map { $0.uppercased() }

        let methods = features.first { $0.hasPrefix("AUTH") }?.split(whereSeparator: { $0 == " " || $0 == "=" }).dropFirst() ?? []
        let answer: Reply
        if methods.contains("PLAIN") || !methods.contains("LOGIN") {
            answer = try await command("AUTH PLAIN " + Data("\0\(username)\0\(password)".utf8).base64EncodedString())
        } else {
            guard try await command("AUTH LOGIN").code == 334 else { throw MailError.signInRefused("AUTH LOGIN") }
            guard try await command(Data(username.utf8).base64EncodedString()).code == 334 else { throw MailError.signInRefused("AUTH LOGIN") }
            answer = try await command(Data(password.utf8).base64EncodedString())
        }
        guard answer.code == 235 else { throw MailError.signInRefused(answer.text) }
    }

    /// The name given to the server. The device's own name would end up in the mail's headers.
    static let hello = "EHLO [127.0.0.1]"

    /// Hands one mail to the server. Until `willTransmit` is called nothing can have been sent; after
    /// it, an error can mean that the mail went out all the same.
    public func send(_ message: Data, from sender: String, to recipient: String, willTransmit: @Sendable () async throws -> Void = {}) async throws {
        guard EmailAddress.isValid(sender) else { throw MailError.invalidAddress(sender) }
        guard EmailAddress.isValid(recipient) else { throw MailError.invalidAddress(recipient) }
        try await expect(250, "MAIL FROM:<\(sender)>")
        try await expect(250, "RCPT TO:<\(recipient)>")
        try await expect(354, "DATA")
        try await willTransmit()
        try await stream.write(Self.dotStuffed(message))
        let answer = try await reply()
        guard answer.code == 250 else { throw MailError.refused(answer.text) }
    }

    /// Clears a mail that failed half way, so the next one starts clean.
    public func reset() async {
        _ = try? await command("RSET")
    }

    public func signOut() async {
        _ = try? await command("QUIT")
        await stream.close()
    }

    /// Lines that start with a dot get another one, and a dot on its own line ends the mail.
    static func dotStuffed(_ message: Data) -> Data {
        var result = Data(capacity: message.count + 16)
        var atLineStart = true
        for byte in message {
            if atLineStart, byte == UInt8(ascii: ".") { result.append(byte) }
            result.append(byte)
            atLineStart = byte == 0x0A
        }
        if !atLineStart { result += Data("\r\n".utf8) }
        return result + Data(".\r\n".utf8)
    }

    // MARK: Commands

    struct Reply: Sendable {
        var code: Int
        var lines: [String]
        var text: String { ([String(code)] + lines).joined(separator: " ") }
    }

    private func expect(_ code: Int, _ line: String) async throws {
        let answer = try await command(line)
        // 251 is a yes too: the server forwards the mail.
        guard answer.code == code || (code == 250 && answer.code == 251) else { throw MailError.refused(answer.text) }
    }

    private func command(_ line: String) async throws -> Reply {
        try await stream.write(Data("\(line)\r\n".utf8))
        return try await reply()
    }

    private func reply() async throws -> Reply {
        var lines: [String] = []
        while true {
            var current = reader
            let line = String(decoding: try await current.line(), as: UTF8.self)
            reader = current
            guard let code = Int(line.prefix(3)), line.prefix(3).count == 3 else { throw MailError.unexpectedResponse(line) }
            lines.append(String(line.dropFirst(4)))
            if line.dropFirst(3).first != "-" { return Reply(code: code, lines: lines) }
        }
    }
}

/// The plain-text conversation before an SMTP connection becomes encrypted: the greeting, `EHLO`,
/// `STARTTLS`. It's kept apart from the network so it can be tested without one.
public struct STARTTLSHandshake: Sendable {
    public enum Action: Hashable, Sendable {
        case needsMore
        case send(Data)
        case startTLS
    }

    private enum State { case greeting, hello, upgrade }
    private var state = State.greeting
    private var buffer = Data()
    private var offersTLS = false

    public init() {}

    /// Takes what the server sent and says what to do next.
    public mutating func receive(_ data: Data) throws -> Action {
        buffer += data
        guard buffer.count < 1 << 16 else { throw MailError.unexpectedResponse("handshake too long") }
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = String(decoding: buffer[..<end], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            buffer = Data(buffer[buffer.index(after: end)...])
            guard let code = Int(line.prefix(3)) else { throw MailError.unexpectedResponse(line) }
            if state == .hello, line.dropFirst(4).uppercased().hasPrefix("STARTTLS") { offersTLS = true }
            if line.dropFirst(3).first == "-" { continue }
            switch state {
            case .greeting:
                guard code == 220 else { throw MailError.cannotConnect(line) }
                state = .hello
                return .send(Data("\(SMTPClient.hello)\r\n".utf8))
            case .hello:
                // Never go on in plain text, which is what someone in between would like.
                guard code == 250, offersTLS else { throw MailError.notEncrypted }
                state = .upgrade
                return .send(Data("STARTTLS\r\n".utf8))
            case .upgrade:
                // Anything after the server's yes was put there by someone else.
                guard code == 220, buffer.isEmpty else { throw MailError.notEncrypted }
                return .startTLS
            }
        }
        return .needsMore
    }
}
